// Teclado físico (Bluetooth ou o Magic Keyboard) no controle.
// O foco do SwiftUI (.focusable + .onKeyPress) não basta: ele só vai para a tela do controle em alguns casos, e as
// teclas se perdiam (no iPad e, até a 2.0.53, também no Mac). Uma vista do UIKit invisível atrás do controle recebe
// as teclas por dois caminhos, sem depender do foco:
//  1. o UIKit: a vista vira a "primeira a responder" (pressesBegan), mesmo tomando a vez da tela do SwiftUI. É por
//     aqui que vem o texto, no idioma do teclado (ç, acentos e pontuação certos);
//  2. só no iPad, o GameController (GCKeyboard), que entrega toda tecla do teclado físico, seja quem for que esteja
//     com ele: garante as setas, Enter, Tab, Esc e Apagar. Ele só conhece o teclado americano, então as letras dele só
//     valem quando a vista não conseguiu a vez no UIKit.
// A mesma tecla vinda pelos dois caminhos vale uma vez só. As teclas ficam para o app quando um campo de texto
// está sendo editado ou quando há outra janela por cima do controle.
import SwiftUI
import UIKit
import GameController

/// Uma tecla do teclado físico.
struct TeclaFisica {
    let tecla: KeyEquivalent
    let caracteres: String
    let modificadores: EventModifiers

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

    /// Escreve alguma coisa (não é seta, Enter… nem atalho)
    var ehTexto: Bool { !caracteres.isEmpty && modificadores.intersection([.command, .option, .control]).isEmpty }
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
        background(CapturaTeclado(ativo: ativo, acao: acao).allowsHitTesting(false))
    }
}

private struct CapturaTeclado: UIViewRepresentable {
    let ativo: Bool
    let acao: (TeclaFisica) -> Bool

    func makeUIView(context: Context) -> VistaTeclado {
        let v = VistaTeclado(); v.isUserInteractionEnabled = false; v.inputAssistantItem.leadingBarButtonGroups = []; v.inputAssistantItem.trailingBarButtonGroups = []
        return v
    }
    func updateUIView(_ v: VistaTeclado, context: Context) {
        v.acao = acao
        v.ativo = ativo
    }
    static func dismantleUIView(_ v: VistaTeclado, coordinator: ()) { v.parar() }
}

/// As teclas são lidas em pressesBegan; só as de acento seguem para o sistema, que conhece o idioma do teclado e devolve
/// a letra pronta em insertText (´ e depois a = á). Por isso ela aceita texto (UIKeyInput), sem teclado na tela.
final class VistaTeclado: UIView, UIKeyInput {
    var acao: ((TeclaFisica) -> Bool)?
    var ativo = true { didSet { if !ativo, isFirstResponder { resignFirstResponder() } else { reivindicar() } } }
    private var relogio: Timer?
    /// Uma tecla de acento foi apertada: a próxima letra também vai para o sistema, que junta as duas
    private var compondo = false

    private let semTeclado = UIView()
    override var inputView: UIView? { semTeclado }
    var autocorrectionType: UITextAutocorrectionType = .no
    var autocapitalizationType: UITextAutocapitalizationType = .none
    var spellCheckingType: UITextSpellCheckingType = .no
    var hasText: Bool { compondo }
    /// Um acento que o sistema mandou solto (´ ¨ ˆ ˜), à espera da letra
    private var solto: Character?
    private static let marcas: [Character: String] = ["´": "\u{301}", "¨": "\u{308}", "ˆ": "\u{302}", "˜": "\u{303}"]
    private func escrever(_ c: Character) { _ = acao?(TeclaFisica(tecla: KeyEquivalent(c), caracteres: String(c), modificadores: [])) }
    /// O sistema escreveu: todo o texto chega por aqui, no idioma do teclado (no Mac, o Enter e o Apagar também).
    func insertText(_ t: String) {
        compondo = false
        guard podeReceber else { return }
        for c in t {
            if c.isNewline { _ = entregar(TeclaFisica(tecla: .return, caracteres: "", modificadores: [])) }
            else if c == "\t" { _ = entregar(TeclaFisica(tecla: .tab, caracteres: "", modificadores: [])) }
            else if let a = solto {
                solto = nil
                let junto = (String(c) + Self.marcas[a]!).precomposedStringWithCanonicalMapping
                if c.isLetter, junto.unicodeScalars.count == 1, let j = junto.first { escrever(j) }
                else { escrever(a); if c != " ", c != a { escrever(c) } }
            }
            else if Self.marcas[c] != nil { solto = c }
            else { escrever(c) }
        }
    }
    func deleteBackward() {
        if compondo || solto != nil { compondo = false; solto = nil; return } // desistiu do acento (ou o sistema vai trocá-lo pela letra pronta)
        guard podeReceber else { return }
        _ = entregar(TeclaFisica(tecla: .delete, caracteres: "", modificadores: []))
    }
    /// As setas, o Tab e os atalhos com ⌥ do controle vêm antes do texto: o sistema ficaria com as setas (Mac) e com o Tab
    /// (que muda o foco entre os botões), e em vários
    /// teclados ⌥N é o til e ⌥M escreve um símbolo.
    private static let teclasDeComando: [String: KeyEquivalent] = [
        UIKeyCommand.inputUpArrow: .upArrow, UIKeyCommand.inputDownArrow: .downArrow, UIKeyCommand.inputLeftArrow: .leftArrow,
        UIKeyCommand.inputRightArrow: .rightArrow, UIKeyCommand.inputHome: .home, UIKeyCommand.inputEnd: .end,
        UIKeyCommand.inputPageUp: .pageUp, UIKeyCommand.inputPageDown: .pageDown, " ": .space, "\t": .tab,
    ]
    private static let comandos: [UIKeyCommand] = {
        func c(_ i: String, _ m: UIKeyModifierFlags) -> UIKeyCommand {
            let c = UIKeyCommand(input: i, modifierFlags: m, action: #selector(VistaTeclado.comando(_:)))
            c.wantsPriorityOverSystemBehavior = true
            if i == "\t" { c.repeatBehavior = .nonRepeatable } // o Voltar vale uma vez só, mesmo segurando
            return c
        }
        return teclasDeComando.keys.filter { $0 != " " }.map { c($0, []) }
            + ["h", "m", "b", "n", " ", UIKeyCommand.inputUpArrow, UIKeyCommand.inputDownArrow, UIKeyCommand.inputLeftArrow, UIKeyCommand.inputRightArrow].map { c($0, .alternate) }
    }()
    override var keyCommands: [UIKeyCommand]? { podeReceber ? Self.comandos : nil }
    @objc private func comando(_ c: UIKeyCommand) {
        compondo = false
        guard let i = c.input, let k = Self.teclasDeComando[i] ?? i.first.map({ KeyEquivalent($0) }) else { return }
        _ = entregar(TeclaFisica(tecla: k, caracteres: "", modificadores: c.modifierFlags.contains(.alternate) ? .option : []))
    }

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
        ativo && window != nil && !temAlgoPorCima && !campoDeTexto
    }
    /// Um campo de texto do app (que não esta vista) está sendo editado. O "Buscar" da lista não conta: com o controle
    /// ou o vídeo aberto ele está coberto, mas o sistema pode deixá-lo com a vez do teclado.
    private var campoDeTexto: Bool { let r = PrimeiroRespondedor.atual(); return r is UIKeyInput && !(r is VistaTeclado) && !(r is UISearchTextField) }

    override var canBecomeFirstResponder: Bool { ativo && window != nil }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { parar(); return }
        VistaTeclado.naTela = self
        #if !targetEnvironment(macCatalyst)
        TecladoGC.ligar()
        #endif
        reivindicar()
        // depois de um campo de texto, de uma folha por cima ou de voltar ao app, a vez volta para cá
        relogio?.invalidate()
        relogio = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.reivindicar() }
    }

    func parar() {
        relogio?.invalidate(); relogio = nil
        pararRepeticao()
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
            guard let k = p.key, podeReceber else { resto.insert(p); continue }
            if acento(k) { compondo = true; pararRepeticao(); resto.insert(p); continue }
            guard let t = TeclaFisica(k) else { resto.insert(p); continue }
            if compondo {
                // a letra que completa o acento (ou o Espaço, que escreve só o acento, ou o Apagar, que desiste dele)
                if t.ehTexto || t.tecla == .delete { ultima = (t.assinatura, Date()); resto.insert(p); continue }
                compondo = false
                if t.tecla == .escape { ultima = (t.assinatura, Date()); usadas.insert(p); continue }
            }
            if t.ehTexto { resto.insert(p); continue } // vai para o sistema, que devolve em insertText
            if solto != nil {
                solto = nil
                if t.tecla == .delete || t.tecla == .escape { ultima = (t.assinatura, Date()); usadas.insert(p); continue }
            }
            if entregar(t) {
                usadas.insert(p); repetir(t, enquanto: ObjectIdentifier(p))
            } else { resto.insert(p) }
        }
        if !resto.isEmpty { super.pressesBegan(resto, with: event) }
    }
    #if !targetEnvironment(macCatalyst)
    /// iPad: tecla vinda do GameController.
    fileprivate func doGC(_ t: TeclaFisica, codigo: GCKeyCode) {
        // com a vez no UIKit, o texto (e a tecla que completa um acento) vem de lá, no idioma do teclado
        if isFirstResponder && (t.ehTexto || compondo || solto != nil) { return }
        if t.ehTexto ? acao?(t) == true : entregar(t) { repetir(t, enquanto: codigo) }
    }
    fileprivate func soltouGC(_ codigo: GCKeyCode) { if repetindo == AnyHashable(codigo) { pararRepeticao() } }
    #endif
    // ---------- repetição e acentos ----------
    // Tecla segurada repete (setas, volume, apagar), como no controle.
    private var repeticao: Timer?, repetindo: AnyHashable?
    private func pararRepeticao() { repeticao?.invalidate(); repeticao = nil; repetindo = nil }
    private func repetir(_ t: TeclaFisica, enquanto p: AnyHashable) {
        pararRepeticao()
        guard [KeyEquivalent.upArrow, .downArrow, .leftArrow, .rightArrow, .delete].contains(t.tecla) || t.caracteres.count == 1 else { return }
        repetindo = p
        repeticao = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: false) { [weak self] _ in
            self?.repeticao = Timer.scheduledTimer(withTimeInterval: 0.12, repeats: true) { [weak self] _ in
                guard let self, self.podeReceber else { self?.pararRepeticao(); return }
                _ = t.ehTexto ? self.acao?(t) : self.entregar(t)
            }
        }
    }
    /// Tecla de acento: escreve alguma coisa, mas chega sem caractere (o sistema espera a letra).
    /// ⌥H, ⌥M, ⌥B e ⌥N são atalhos do controle (em vários teclados ⌥N seria o til).
    private func acento(_ k: UIKey) -> Bool {
        guard k.characters.isEmpty, k.modifierFlags.intersection([.command, .control]).isEmpty else { return false }
        if k.modifierFlags.contains(.alternate), "hmbn".contains(k.charactersIgnoringModifiers.lowercased()), !k.charactersIgnoringModifiers.isEmpty { return false }
        let c = k.keyCode.rawValue
        return (0x04...0x27).contains(c) || (0x2D...0x38).contains(c) || c == 0x64 || c == 0x87
    }
    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if let r = repetindo, presses.contains(where: { AnyHashable(ObjectIdentifier($0)) == r }) { pararRepeticao() }
        let resto = presses.subtracting(usadas); usadas.subtract(presses)
        if !resto.isEmpty { super.pressesEnded(resto, with: event) }
    }
    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        pararRepeticao()
        let resto = presses.subtracting(usadas); usadas.subtract(presses)
        if !resto.isEmpty { super.pressesCancelled(resto, with: event) }
    }
    override func pressesChanged(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        let resto = presses.subtracting(usadas)
        if !resto.isEmpty { super.pressesChanged(resto, with: event) }
    }
}

#if !targetEnvironment(macCatalyst)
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
            MainActor.assumeIsolated {
                guard apertou else { VistaTeclado.naTela?.soltouGC(codigo); return }
                guard let v = VistaTeclado.naTela, v.podeReceber, let t = TeclaFisica(codigo, teclado) else { return }
                v.doGC(t, codigo: codigo)
            }
        }
    }
}

#endif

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
    /// TV (Android TV/Google TV): o mesmo mapa de teclaFisica (setas, Enter, Tab, Home, Page Up/Down e as do Option).
    static let tv: [String: String] = setas.merging([
        "BACK": "Tab", "DEL": "⌫", "HOME": "Home", "CH_UP": "PgUp", "CH_DOWN": "PgDn", "MENU": "⌥N",
        "VOL_UP": "⌥↑", "VOL_DOWN": "⌥↓", "MUTE": "⌥M", "PLAY_PAUSE": "⌥Espaço", "REWIND": "⌥←", "FORWARD": "⌥→",
    ]) { a, _ in a }
    /// Infravermelho: o mesmo mapa de teclaFisicaIr (e de TECLAS_IR_FISICAS na página web).
    static let ir: [String: String] = {
        var r = setas.merging([
            "BACK": "Tab", "CH_UP": "]", "CH_DOWN": "[", "VOL_UP": "+", "VOL_DOWN": "−", "MUTE": "M", "GUIDE": "G", "INFO": "I", "MENU": "N",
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
