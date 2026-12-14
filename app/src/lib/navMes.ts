// Cabecalho de navegacao por mes (Resumo, Extrato, Revisar): setas para
// mes anterior/seguinte e, tocando no nome do mes, um seletor nativo para
// pular direto para qualquer mes.
import { ehIos } from './instalar';

export function deslocarMeses(ciclo: string, meses: number): string {
  const d = new Date(`${ciclo}T00:00:00`);
  d.setMonth(d.getMonth() + meses);
  return d.toISOString().slice(0, 10);
}

export function htmlNavMes(titulo: string, ciclo: string): string {
  return `
    <div class="nav-mes">
      <button type="button" id="btn-mes-anterior" aria-label="Mês anterior">&lsaquo;</button>
      <label class="titulo-mes">
        <h1>${titulo} <span class="seta-mes" aria-hidden="true">&#9662;</span></h1>
        <input type="month" id="seletor-mes" value="${ciclo.slice(0, 7)}" aria-label="Escolher mês">
      </label>
      <button type="button" id="btn-mes-seguinte" aria-label="Mês seguinte">&rsaquo;</button>
    </div>`;
}

// `ir` recebe o ciclo de destino (sempre o dia 1 do mes).
export function ligarNavMes(page: HTMLElement, ciclo: string, ir: (ciclo: string) => void): void {
  // Uma navegacao por tela: no iPhone, girar a roleta e tocar numa seta
  // dispararia o blur do seletor e o clique da seta, um apos o outro.
  let navegando = false;
  const irUmaVez = (destino: string) => {
    if (navegando) return;
    navegando = true;
    ir(destino);
  };
  page.querySelector('#btn-mes-anterior')!.addEventListener('click', () => irUmaVez(deslocarMeses(ciclo, -1)));
  page.querySelector('#btn-mes-seguinte')!.addEventListener('click', () => irUmaVez(deslocarMeses(ciclo, 1)));

  const seletor = page.querySelector<HTMLInputElement>('#seletor-mes')!;
  // Navegador sem seletor de mes (ex.: Firefox no computador): fica so com as setas.
  if (seletor.type !== 'month') {
    seletor.remove();
    page.querySelector('.seta-mes')?.remove();
    return;
  }
  // No computador o clique no campo nao abre o calendario sozinho.
  seletor.addEventListener('click', () => {
    try {
      seletor.showPicker?.();
    } catch {
      /* ja aberto ou nao permitido: o toque nativo resolve */
    }
  });
  const escolher = () => {
    if (/^\d{4}-\d{2}$/.test(seletor.value) && `${seletor.value}-01` !== ciclo) irUmaVez(`${seletor.value}-01`);
  };
  // No iPhone o seletor e uma roleta que dispara 'change' a cada giro: navegar
  // ali fecharia a roleta antes de ela escolher o ano. Navega quando o
  // seletor fecha (blur). Nos outros, 'change' so vem ao confirmar.
  seletor.addEventListener(ehIos() ? 'blur' : 'change', escolher);
}
