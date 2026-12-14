import { supabase } from '../lib/supabaseClient';
import { navigate } from '../router';

// Cadastro do TOTP em andamento. Fica no localStorage (nao sessionStorage):
// no iPhone, tocar no link otpauth:// leva ao app Senhas, e o iOS pode
// ENCERRAR o app instalado nesse meio-tempo, o que apaga o sessionStorage. Sem
// a pendencia, a volta geraria uma chave nova e a salva no Senhas nao valeria.
// Amarrada ao usuario (outra conta no mesmo aparelho nunca ve esta chave),
// expira em 30 minutos e e apagada no sucesso, no cancelamento e na troca de
// conta. A sessao do Supabase, guardada no mesmo lugar, vale mais que ela.
const CHAVE_CADASTRO = 'mfa-cadastro-pendente';
const VALIDADE_CADASTRO_MS = 30 * 60_000;
type CadastroPendente = { id: string; qr: string; chave: string; uri: string; uid: string; criado: number };

function lerCadastroPendente(uid: string | undefined): CadastroPendente | null {
  try {
    const c = JSON.parse(localStorage.getItem(CHAVE_CADASTRO) ?? 'null');
    const valido =
      c && typeof c.id === 'string' && typeof c.qr === 'string' && typeof c.chave === 'string' &&
      typeof c.uri === 'string' && typeof c.criado === 'number';
    if (!valido || !uid || c.uid !== uid || Date.now() - c.criado > VALIDADE_CADASTRO_MS) {
      localStorage.removeItem(CHAVE_CADASTRO);
      return null;
    }
    return c;
  } catch {
    localStorage.removeItem(CHAVE_CADASTRO);
    return null;
  }
}

export async function renderLogin(root: HTMLElement): Promise<void> {
  root.innerHTML = `
    <div class="auth-screen">
      <h1>Finanças</h1>
      <form id="login-form" class="form">
        <label>E-mail<input type="email" name="email" required autocomplete="username"></label>
        <label>Senha<input type="password" name="password" required autocomplete="current-password"></label>
        <button type="submit">Entrar</button>
        <p class="msg erro" id="login-erro" hidden></p>
      </form>
      <form id="mfa-form" class="form" hidden>
        <label>Código do autenticador<input type="text" name="codigo" inputmode="numeric" pattern="[0-9]*" required autocomplete="one-time-code"></label>
        <button type="submit">Confirmar</button>
        <p class="msg erro" id="mfa-erro" hidden></p>
        <button type="button" class="btn-link" id="btn-trocar-conta">Entrar com outra conta</button>
      </form>
      <form id="cadastro-mfa-form" class="form" hidden>
        <p class="msg">Primeiro acesso: ative a verificação em duas etapas.</p>
        <p class="msg"><strong>Neste celular:</strong> toque no botão abaixo. No iPhone ele abre o app Senhas
          (ou os Ajustes &gt; Senhas), que passa a gerar o código: escolha onde guardar e volte aqui.
          Ao tocar no campo do código, o próprio iPhone sugere o número.</p>
        <a id="mfa-link" class="botao" hidden>Adicionar ao autenticador deste celular</a>
        <p class="msg"><strong>Em outro aparelho:</strong> leia o QR code com o app autenticador
          (Senhas do iPhone, Google Authenticator, Microsoft Authenticator…).</p>
        <img id="mfa-qr" alt="QR code do autenticador" width="200" height="200" hidden>
        <label>Ou copie esta chave para o autenticador<input type="text" id="mfa-chave" readonly></label>
        <button type="button" class="btn-secundario" id="btn-copiar-chave">Copiar chave</button>
        <label>Código do autenticador<input type="text" name="codigo" inputmode="numeric" pattern="[0-9]*" required autocomplete="one-time-code"></label>
        <button type="submit">Ativar e entrar</button>
        <p class="msg erro" id="cadastro-mfa-erro" hidden></p>
        <button type="button" class="btn-link" id="btn-cancelar-cadastro">Entrar com outra conta</button>
      </form>
    </div>
  `;

  const loginForm = root.querySelector<HTMLFormElement>('#login-form')!;
  const mfaForm = root.querySelector<HTMLFormElement>('#mfa-form')!;
  const loginErro = root.querySelector<HTMLParagraphElement>('#login-erro')!;
  const mfaErro = root.querySelector<HTMLParagraphElement>('#mfa-erro')!;

  loginForm.addEventListener('submit', async (e) => {
    e.preventDefault();
    loginErro.hidden = true;
    const dados = new FormData(loginForm);

    const { error } = await supabase.auth.signInWithPassword({
      email: String(dados.get('email')),
      password: String(dados.get('password')),
    });

    if (error) {
      loginErro.textContent = error.message;
      loginErro.hidden = false;
      return;
    }

    await afterPasswordStep();
  });

  // O banco exige senha + codigo (aal2). Sessao so com senha fica neste passo.
  async function afterPasswordStep(): Promise<void> {
    const { data: aal } = await supabase.auth.mfa.getAuthenticatorAssuranceLevel();
    if (aal?.currentLevel === 'aal2') {
      navigate('/');
      return;
    }
    loginForm.hidden = true;
    if (aal?.nextLevel === 'aal2') {
      mfaForm.hidden = false;
      mfaForm.querySelector<HTMLInputElement>('input[name="codigo"]')?.focus();
    } else {
      await iniciarCadastroMfa();
    }
  }

  // Primeiro fator TOTP (ESPECIFICACAO.md 0.6 e 15.3). Conta sem fator
  // verificado nao ve dado nenhum (o banco exige aal2), entao o cadastro do
  // primeiro fator acontece aqui, logo depois da senha. Fatores nao
  // verificados que sobraram de uma tentativa anterior sao removidos antes.
  const cadastroForm = root.querySelector<HTMLFormElement>('#cadastro-mfa-form')!;
  const cadastroErro = root.querySelector<HTMLParagraphElement>('#cadastro-mfa-erro')!;
  let fatorNovo: string | null = null;

  // No iPhone o cadastro acontece no proprio aparelho: o link otpauth:// abre
  // o app Senhas. Se o iOS recarregar a pagina enquanto ela esta la, o
  // cadastro em andamento e retomado (localStorage, ver CHAVE_CADASTRO) em vez de gerar uma
  // chave nova, que invalidaria a que ela acabou de salvar.
  async function iniciarCadastroMfa(): Promise<void> {
    cadastroForm.hidden = false;
    cadastroErro.hidden = true;
    const { data: fatores } = await supabase.auth.mfa.listFactors();
    const { data: sessao } = await supabase.auth.getSession();
    const uid = sessao.session?.user.id;
    const pendente = lerCadastroPendente(uid);
    const retomar = pendente && (fatores?.all ?? []).some((f) => f.id === pendente.id && f.status !== 'verified');
    let cadastro = retomar ? pendente : null;
    if (!cadastro) {
      for (const f of fatores?.all ?? []) {
        if (f.status !== 'verified') await supabase.auth.mfa.unenroll({ factorId: f.id });
      }
      const { data, error } = await supabase.auth.mfa.enroll({
        factorType: 'totp',
        friendlyName: 'Autenticador',
        issuer: 'Finanças',
      });
      if (error || !data) {
        cadastroErro.textContent = `Não foi possível iniciar o cadastro (${error?.message ?? 'sem resposta'}).`;
        cadastroErro.hidden = false;
        return;
      }
      cadastro = { id: data.id, qr: data.totp.qr_code, chave: data.totp.secret, uri: data.totp.uri, uid: uid ?? '', criado: Date.now() };
      localStorage.setItem(CHAVE_CADASTRO, JSON.stringify(cadastro));
    }
    fatorNovo = cadastro.id;
    // Atribuidos pela propriedade do DOM, nunca interpolados no HTML: o Auth
    // devolve um data URI que pode ter aspas (nota historica da secao 9).
    const qr = root.querySelector<HTMLImageElement>('#mfa-qr')!;
    qr.src = cadastro.qr;
    qr.hidden = false;
    const link = root.querySelector<HTMLAnchorElement>('#mfa-link')!;
    if (cadastro.uri.startsWith('otpauth://')) {
      link.href = cadastro.uri;
      link.hidden = false;
    }
    root.querySelector<HTMLInputElement>('#mfa-chave')!.value = cadastro.chave;
  }

  root.querySelector('#btn-copiar-chave')!.addEventListener('click', async (e) => {
    const botao = e.currentTarget as HTMLButtonElement;
    const campo = root.querySelector<HTMLInputElement>('#mfa-chave')!;
    try {
      await navigator.clipboard.writeText(campo.value);
      botao.textContent = 'Chave copiada';
    } catch {
      campo.select();
      botao.textContent = 'Selecione e copie a chave acima';
    }
  });

  cadastroForm.addEventListener('submit', async (e) => {
    e.preventDefault();
    cadastroErro.hidden = true;
    if (!fatorNovo) return;
    const codigo = String(new FormData(cadastroForm).get('codigo')).trim();
    const { error } = await supabase.auth.mfa.challengeAndVerify({ factorId: fatorNovo, code: codigo });
    if (error) {
      cadastroErro.textContent = `Código não aceito (${error.message}). Confira se o código é da entrada "Finanças" criada agora (se houver uma antiga, apague-a) e se o horário do celular está automático.`;
      cadastroErro.hidden = false;
      return;
    }
    localStorage.removeItem(CHAVE_CADASTRO);
    navigate('/');
  });

  root.querySelector('#btn-cancelar-cadastro')!.addEventListener('click', async () => {
    localStorage.removeItem(CHAVE_CADASTRO);
    await supabase.auth.signOut();
    cadastroForm.hidden = true;
    fatorNovo = null;
    loginForm.hidden = false;
  });

  root.querySelector('#btn-trocar-conta')!.addEventListener('click', async () => {
    localStorage.removeItem(CHAVE_CADASTRO);
    await supabase.auth.signOut();
    mfaForm.hidden = true;
    loginForm.hidden = false;
  });

  // Ja existe sessao (ex.: app fechado entre a senha e o codigo): retoma do passo certo.
  const { data: sessaoAtual } = await supabase.auth.getSession();
  if (sessaoAtual.session) await afterPasswordStep();

  mfaForm.addEventListener('submit', async (e) => {
    e.preventDefault();
    mfaErro.hidden = true;
    const dados = new FormData(mfaForm);
    const codigo = String(dados.get('codigo'));

    // listFactors consulta o servidor; se essa chamada falhar (rede, pagina
    // recarregada pela atualizacao do app), usa os fatores que vieram com a
    // propria sessao. A mensagem mostra o erro real em vez de "sem fator".
    const { data: factors, error: factorsError } = await supabase.auth.mfa.listFactors();
    let factorId = factors?.totp?.[0]?.id;
    if (!factorId) {
      const { data: sessao } = await supabase.auth.getSession();
      factorId = sessao.session?.user.factors?.find((f) => f.factor_type === 'totp' && f.status === 'verified')?.id;
    }
    if (!factorId) {
      mfaErro.textContent = factorsError
        ? `Não foi possível consultar o MFA (${factorsError.message}). Toque em "Entrar com outra conta" e entre de novo.`
        : 'Nenhum fator de MFA encontrado para esta conta.';
      mfaErro.hidden = false;
      return;
    }

    const { error } = await supabase.auth.mfa.challengeAndVerify({ factorId, code: codigo });
    if (error) {
      mfaErro.textContent = error.message;
      mfaErro.hidden = false;
      return;
    }

    navigate('/');
  });
}
