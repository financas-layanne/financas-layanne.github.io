// Apenas formatacao de exibicao. Nenhum calculo financeiro vive aqui --
// esse e o papel exclusivo das views do banco (ver ESPECIFICACAO.md secao 3).

export function formatBRL(valor: number | null | undefined): string {
  return (valor ?? 0).toLocaleString('pt-BR', { style: 'currency', currency: 'BRL' });
}

export function todayISO(): string {
  const d = new Date();
  const tzOffsetMs = d.getTimezoneOffset() * 60_000;
  return new Date(d.getTime() - tzOffsetMs).toISOString().slice(0, 10);
}

export function rotuloCiclo(ciclo: string): string {
  return new Date(`${ciclo}T00:00:00`).toLocaleDateString('pt-BR', { month: 'long', year: 'numeric' });
}

export function formatData(data: string): string {
  return new Date(`${data}T00:00:00`).toLocaleDateString('pt-BR');
}

// "02/10/2026 a 03/11/2026" -- o intervalo de datas que o ciclo cobre.
export function rotuloPeriodo(inicio: string, fim: string): string {
  return `${formatData(inicio)} a ${formatData(fim)}`;
}

const ROTULO_MEIO: Record<string, string> = {
  pix: 'Pix',
  credito: 'Crédito',
  debito: 'Débito',
  dinheiro: 'Dinheiro',
  boleto: 'Boleto',
  folha: 'Folha',
};

export function rotuloMeio(meio: string | null | undefined): string {
  if (!meio) return '';
  return ROTULO_MEIO[meio] ?? meio;
}

const ROTULO_ORIGEM: Record<string, string> = {
  avulso: 'Avulso',
  recorrente: 'Recorrente',
  parcelamento: 'Parcela',
  banco: 'Do banco, a revisar',
  desconto: 'Desconto em folha',
};

export function rotuloOrigem(origem: string | null | undefined): string {
  if (!origem) return '';
  return ROTULO_ORIGEM[origem] ?? origem;
}

// Texto vindo do banco (descricoes digitadas ou do extrato) antes de entrar
// em innerHTML.
export function esc(texto: string | null | undefined): string {
  return String(texto ?? '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;');
}

// Valores digitados. Os campos de valor sao type="text" inputmode="decimal":
// com type="number", o Chrome em pt-BR descarta a virgula ("12,50" virava
// 1250) e o Safari do iPhone deixa digitar qualquer coisa e entrega '' sem
// aviso. Aceita "12,50", "1.234,56", "12.5", "1.500" (dinheiro: mil e
// quinhentos) e "R$ -10,00". Devolve null se vazio ou invalido.
export function lerDecimal(texto: FormDataEntryValue | string | null | undefined, casas = 2): number | null {
  let s = String(texto ?? '').replace(/R\$|\s/g, '');
  if (!s) return null;
  const negativo = /^[-\u2212]/.test(s);
  s = s.replace(/^[-\u2212]/, '');
  if (!/^[\d.,]+$/.test(s)) return null;
  const virgula = s.lastIndexOf(',');
  const ponto = s.lastIndexOf('.');
  let inteiro: string;
  let fracao = '';
  if (virgula >= 0 && ponto >= 0) {
    // Um separador decimal (o ultimo) e o outro so como milhar: 1.234,56 / 1,234.56
    const sep = Math.max(virgula, ponto);
    const milhar = sep === virgula ? '.' : ',';
    const parteInteira = s.slice(0, sep);
    const grupos = new RegExp(`^[1-9]\\d{0,2}(\\${milhar}\\d{3})+$`);
    if (!grupos.test(parteInteira)) return null;
    inteiro = parteInteira.split(milhar).join('');
    fracao = s.slice(sep + 1);
  } else if (virgula >= 0) {
    if (s.indexOf(',') !== virgula) return null;
    inteiro = s.slice(0, virgula);
    fracao = s.slice(virgula + 1);
  } else if (ponto >= 0 && casas <= 2 && /^[1-9]\d{0,2}(\.\d{3})+$/.test(s)) {
    inteiro = s.replace(/\./g, '');
  } else if (ponto >= 0) {
    if (s.indexOf('.') !== ponto) return null;
    inteiro = s.slice(0, ponto);
    fracao = s.slice(ponto + 1);
  } else {
    inteiro = s;
  }
  if (!/^\d*$/.test(inteiro) || !/^\d*$/.test(fracao) || (!inteiro && !fracao) || fracao.length > casas) return null;
  const n = Number(`${inteiro || '0'}.${fracao || '0'}`);
  return negativo ? -n : n;
}

// Valor do banco para dentro de um campo de texto: "12,50" (sem milhar).
export function decimalCampo(valor: number | string | null | undefined, casas = 2, minimo = casas): string {
  if (valor == null || valor === '') return '';
  const n = Number(valor);
  if (!Number.isFinite(n)) return '';
  return n.toLocaleString('pt-BR', { minimumFractionDigits: minimo, maximumFractionDigits: casas, useGrouping: false });
}

// Atributos comuns dos campos de valor.
export const CAMPO_DECIMAL = 'type="text" inputmode="decimal" autocomplete="off" autocorrect="off" spellcheck="false"';
