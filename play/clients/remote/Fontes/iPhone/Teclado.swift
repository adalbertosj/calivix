// Teclado físico (Bluetooth ou o Magic Keyboard) no controle.
// No Mac, as teclas chegam ao controle pelo foco do SwiftUI (.focusable + .onKeyPress). No iPad isso não basta:
// o foco do teclado só vai para a tela do controle em alguns casos, e as teclas se perdiam. Lá, uma vista do UIKit
// invisível atrás do controle recebe as teclas por dois caminhos, sem depender do foco:
//  1. o GameController (GCKeyboard), que entrega toda tecla do teclado físico, seja quem for que esteja com ele;
//  2. o UIKit: a vista vira a "primeira a responder" (pressesBegan), mesmo tomando a vez da tela do SwiftUI.
// A mesma tecla vinda pelos dois caminhos vale uma vez só. As teclas ficam para o app quando um campo de texto
// está sendo editado ou quando há outra janela por cima do controle.
import SwiftUI
import UIKit
import GameController

/// Uma tecla, do onKeyPress (Mac) ou do UIKit (iPad).
struct TeclaFisica {
    let tecla: KeyEquivalent
    let caracteres: String
    let modificadores: EventModifiers

    init(_ k: KeyPress) { tecla = k.key; caracteres = k.characters; modificadores = k.modifiers }

    init?(_ k: UIKey) {
        let especiais: [UIKeyboardHIDUsage: KeyEquivalent] = [
            .keyboardUpArrow: .upArrow, .keyboardDownArrow: .downArrow, .keyboardLeftArrow: .leftArrow,
            .keyboardRightArrow: .rightArrow, .keyboardReturnOrEnter: .return, .keypadEnter: .return,
            .keyboardEscape: .escape, .keyboardDeleteOrBackspace: .delete, .keyboardDeleteForward: .deleteForward,
            .keyboardHome: .home, .keyboardEnd: .end, .keyboardPageUp: .pageUp, .keyboardPageDown: .pageDown,
            .keyboardTab: .tab, .keyboardSpacebar: .space,
        ]
        var m: EventModifiers = []
        if k.modifierFlags.contains(.command) { m.insert(.command) }
        if k.modifierFlags.contains(.control) { m.insert(.control) }
        if k.modifierFlags.contains(.alternate) { m.insert(.option) }
        if k.modifierFlags.contains(.shift) { m.insert(.shift) }
        modificadores = m
        if let e = especiais[k.keyCode] {
            tecla = e; caracteres = e == .space ? " " : ""
        } else if let c = k.charactersIgnoringModifiers.first {
            tecla = KeyEquivalent(c); caracteres = k.characters
        } else { return nil }
    }

    init(tecla: KeyEquivalent, caracteres: String, modificadores: EventModifiers) {
        self.tecla = tecla; self.caracteres = caracteres; self.modificadores = modificadores
    }

    /// Do GameController: a posição da tecla (o mapa é o do teclado americano) e os modificadores apertados.
    init?(_ c: GCKeyCode, _ t: GCKeyboardInput) {
        func ap(_ a: GCKeyCode, _ b: GCKeyCode) -> Bool { t.button(forKeyCode: a)?.isPressed == true || t.button(forKeyCode: b)?.isPressed == true }
        var m: EventModifiers = []
        if ap(.leftGUI, .rightGUI) { m.insert(.command) }
        if ap(.leftControl, .rightControl) { m.insert(.control) }
        if ap(.leftAlt, .rightAlt) { m.insert(.option) }
        let shift = ap(.leftShift, .rightShift)
        if shift { m.insert(.shift) }
        let especiais: [GCKeyCode: KeyEquivalent] = [
            .upArrow: .upArrow, .downArrow: .downArrow, .leftArrow: .leftArrow, .rightArrow: .rightArrow,
            .returnOrEnter: .return, .keypadEnter: .return, .escape: .escape, .deleteOrBackspace: .delete,
            .deleteForward: .deleteForward, .home: .home, .end: .end, .pageUp: .pageUp, .pageDown: .pageDown, .tab: .tab,
        ]
        if let e = especiais[c] { self.init(tecla: e, caracteres: "", modificadores: m); return }
        let letras: [GCKeyCode] = [.keyA, .keyB, .keyC, .keyD, .keyE, .keyF, .keyG, .keyH, .keyI, .keyJ, .keyK, .keyL, .keyM,
                                   .keyN, .keyO, .keyP, .keyQ, .keyR, .keyS, .keyT, .keyU, .keyV, .keyW, .keyX, .keyY, .keyZ]
        let numeros: [GCKeyCode] = [.zero, .one, .two, .three, .four, .five, .six, .seven, .eight, .nine]
        let teclado: [GCKeyCode] = [.keypad0, .keypad1, .keypad2, .keypad3, .keypad4, .keypad5, .keypad6, .keypad7, .keypad8, .keypad9]
        var base: Character?, comShift: Character?
        if let i = letras.firstIndex(of: c) { let l = Character(UnicodeScalar(UInt8(97 + i))); base = l; comShift = Character(l.uppercased()) }
        else if let i = numeros.firstIndex(of: c) { base = Character("\(i)") }
        else if let i = teclado.firstIndex(of: c) { base = Character("\(i)"); comShift = base }
        else {
            let outros: [GCKeyCode: (Character, Character)] = [
                .spacebar: (" ", " "), .hyphen: ("-", "_"), .equalSign: ("=", "+"), .openBracket: ("[", "{"),
                .closeBracket: ("]", "}"), .comma: (",", "<"), .period: (".", ">"), .keypadPlus: ("+", "+"), .keypadHyphen: ("-", "-"),
            ]
            if let o = outros[c] { base = o.0; comShift = o.1 }
        }
        guard let b = base else { return nil }
        let ch = shift ? (comShift ?? b) : b
        self.init(tecla: b == " " ? .space : KeyEquivalent(b), caracteres: String(ch), modificadores: m)
    }

    /// Para reconhecer a mesma tecla chegando pelos dois caminhos.
    var assinatura: String {
        let comando = !modificadores.intersection([.command, .option, .control]).isEmpty
        let k = comando || caracteres.isEmpty ? String(tecla.character).lowercased() : caracteres
        return "\(k)|\(modificadores.rawValue)"
    }
}

extension View {
    /// Manda as teclas do teclado físico para `acao` (que devolve true quando usou a tecla).
    func teclasFisicas(ativo: Bool, foco: FocusState<Bool>.Binding, acao: @escaping (TeclaFisica) -> Bool) -> some View {
        #if targetEnvironment(macCatalyst)
        return self
            .focusable(ativo)
            .focused(foco)
            .focusEffectDisabled()
            .onKeyPress(phases: .down) { k in acao(TeclaFisica(k)) ? .handled : .ignored }
            .onAppear { foco.wrappedValue = true }
        #else
        return background(CapturaTeclado(ativo: ativo, acao: acao).allowsHitTesting(false))
        #endif
    }
}

#if !targetEnvironment(macCatalyst)
private struct CapturaTeclado: UIViewRepresentable {
    let ativo: Bool
    let acao: (TeclaFisica) -> Bool

    func makeUIView(context: Context) -> VistaTeclado {
        let v = VistaTeclado(); v.isUserInteractionEnabled = false; return v
    }
    func updateUIView(_ v: VistaTeclado, context: Context) {
        v.acao = acao
        v.ativo = ativo
    }
    static func dismantleUIView(_ v: VistaTeclado, coordinator: ()) { v.parar() }
}

final class VistaTeclado: UIView {
    var acao: ((TeclaFisica) -> Bool)?
    var ativo = true { didSet { if !ativo, isFirstResponder { resignFirstResponder() } else { reivindicar() } } }
    private var relogio: Timer?
    /// As teclas que esta vista usou: o fim delas (pressesEnded) também não segue adiante.
    private var usadas = Set<UIPress>()
    private var ultima: (assinatura: String, quando: Date)?

    /// O controle que está na tela (só um por vez) recebe as teclas do GameController.
    static weak var naTela: VistaTeclado?

    /// Passa a tecla adiante, uma vez só mesmo que chegue pelos dois caminhos. Devolve true quando foi usada.
    func entregar(_ t: TeclaFisica) -> Bool {
        if let u = ultima, u.assinatura == t.assinatura, Date().timeIntervalSince(u.quando) < 0.12 { return true }
        guard acao?(t) == true else { return false }
        ultima = (t.assinatura, Date())
        return true
    }

    /// Pode receber teclas agora: na tela, ativo, sem campo de texto sendo editado e sem janela por cima.
    var podeReceber: Bool {
        ativo && window != nil && !temAlgoPorCima && !(PrimeiroRespondedor.atual() is UIKeyInput)
    }

    override var canBecomeFirstResponder: Bool { ativo && window != nil }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { parar(); return }
        VistaTeclado.naTela = self
        TecladoGC.ligar()
        reivindicar()
        // depois de um campo de texto, de uma folha por cima ou de voltar ao app, a vez volta para cá
        relogio?.invalidate()
        relogio = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.reivindicar() }
    }

    func parar() {
        relogio?.invalidate(); relogio = nil
        if isFirstResponder { resignFirstResponder() }
        if VistaTeclado.naTela === self { VistaTeclado.naTela = nil }
    }

    /// Toma a vez do teclado, inclusive da tela do SwiftUI (que costuma ficar com ela); só não de um campo de texto.
    private func reivindicar() {
        guard !isFirstResponder, podeReceber else { return }
        becomeFirstResponder()
    }

    /// Uma folha ou outra tela apresentada por cima do controle: as teclas ficam para ela.
    private var temAlgoPorCima: Bool {
        var r: UIResponder? = self
        while let x = r {
            if let vc = x as? UIViewController { return vc.presentedViewController != nil }
            r = x.next
        }
        return false
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        var resto = Set<UIPress>()
        for p in presses {
            if let k = p.key, let t = TeclaFisica(k), podeReceber, entregar(t) { usadas.insert(p) } else { resto.insert(p) }
        }
        if !resto.isEmpty { super.pressesBegan(resto, with: event) }
    }
    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        let resto = presses.subtracting(usadas); usadas.subtract(presses)
        if !resto.isEmpty { super.pressesEnded(resto, with: event) }
    }
    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        let resto = presses.subtracting(usadas); usadas.subtract(presses)
        if !resto.isEmpty { super.pressesCancelled(resto, with: event) }
    }
    override func pressesChanged(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        let resto = presses.subtracting(usadas)
        if !resto.isEmpty { super.pressesChanged(resto, with: event) }
    }
}

/// O teclado físico pelo GameController: chega mesmo quando outra vista está com a vez do teclado no UIKit.
@MainActor
private enum TecladoGC {
    static var ligado = false
    static func ligar() {
        guard !ligado else { prender(); return }
        ligado = true
        prender()
        NotificationCenter.default.addObserver(forName: .GCKeyboardDidConnect, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { prender() }
        }
    }
    private static func prender() {
        guard let entrada = GCKeyboard.coalesced?.keyboardInput else { return }
        entrada.keyChangedHandler = { teclado, _, codigo, apertou in
            guard apertou else { return }
            MainActor.assumeIsolated {
                guard let v = VistaTeclado.naTela, v.podeReceber, let t = TeclaFisica(codigo, teclado) else { return }
                _ = v.entregar(t)
            }
        }
    }
}

/// Quem está recebendo o teclado agora (um campo de texto sendo editado, por exemplo), ou nil.
private enum PrimeiroRespondedor {
    nonisolated(unsafe) static weak var achado: UIResponder?
    static func atual() -> UIResponder? {
        achado = nil
        UIApplication.shared.sendAction(#selector(UIResponder.calivixAcharPrimeiro), to: nil, from: nil, for: nil)
        return achado
    }
}
extension UIResponder {
    @objc fileprivate func calivixAcharPrimeiro() { PrimeiroRespondedor.achado = self }
}
#endif

// ---------- etiquetas das teclas ----------
// Embaixo de cada botão do controle, a tecla do teclado físico que o aciona (como no Feixe e na página web).
// Só com um teclado físico (no Mac, sempre; no iPhone/iPad, quando um teclado está ligado) e com o Teclado ativado.

/// Há um teclado físico ligado? (o GameController avisa quando um teclado liga ou desliga)
final class TecladoFisico: ObservableObject {
    static let shared = TecladoFisico()
    @Published private(set) var ligado: Bool
    private init() {
        #if targetEnvironment(macCatalyst)
        ligado = true
        #else
        ligado = GCKeyboard.coalesced != nil
        NotificationCenter.default.addObserver(forName: .GCKeyboardDidConnect, object: nil, queue: .main) { [weak self] _ in self?.ligado = true }
        NotificationCenter.default.addObserver(forName: .GCKeyboardDidDisconnect, object: nil, queue: .main) { [weak self] _ in
            self?.ligado = GCKeyboard.coalesced != nil
        }
        #endif
    }
}

enum EtiquetasTeclado {
    private static let setas = ["UP": "↑", "DOWN": "↓", "LEFT": "←", "RIGHT": "→", "OK": "↵"]
    /// TV (Android TV/Google TV): o mesmo mapa de teclaFisica (setas, Enter, Esc, Home, Page Up/Down e as do Option).
    static let tv: [String: String] = setas.merging([
        "BACK": "Esc", "DEL": "⌫", "HOME": "Home", "CH_UP": "PgUp", "CH_DOWN": "PgDn", "MENU": "⌥N",
        "VOL_UP": "⌥↑", "VOL_DOWN": "⌥↓", "MUTE": "⌥M", "PLAY_PAUSE": "⌥Espaço", "REWIND": "⌥←", "FORWARD": "⌥→",
    ]) { a, _ in a }
    /// Infravermelho: o mesmo mapa de teclaFisicaIr (e de TECLAS_IR_FISICAS na página web).
    static let ir: [String: String] = {
        var r = setas.merging([
            "BACK": "Esc", "CH_UP": "]", "CH_DOWN": "[", "VOL_UP": "+", "VOL_DOWN": "−", "MUTE": "M", "GUIDE": "G", "INFO": "I", "MENU": "N",
            "EXIT": "S", "LAST": "L", "POWER": "P", "PLAY_PAUSE": "Espaço", "REWIND": ",", "FORWARD": ".",
            "RED": "R", "GREEN": "V", "YELLOW": "A", "BLUE": "Z",
        ]) { a, _ in a }
        for n in 0...9 { r["NUM_\(n)"] = "\(n)" }
        return r
    }()
}

/// A caixinha com a tecla (uns 9 pontos, cinza claro, meio transparente).
struct EtiquetaTecla: View {
    let texto: String
    var body: some View {
        Text(texto).font(.system(size: 9, weight: .semibold)).lineLimit(1).fixedSize()
            .padding(.horizontal, 4).padding(.vertical, 1)
            .foregroundStyle(Color.white.opacity(0.75))
            .background(Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.white.opacity(0.2)))
            .opacity(0.8)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

extension View {
    /// Põe a etiqueta embaixo, dentro do botão (nil = sem etiqueta).
    @ViewBuilder func etiquetaTecla(_ texto: String?) -> some View {
        if let texto { overlay(alignment: .bottom) { EtiquetaTecla(texto: texto).padding(.bottom, 3) } }
        else { self }
    }
}
