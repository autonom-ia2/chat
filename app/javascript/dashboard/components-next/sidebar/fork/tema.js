// Classes do menu novo (#1617) nos dois visuais: o padrão (claro e escuro pelos tokens n-*) e a barra com cor de
// marca (useBrandedSidebar, fundo navy no claro). Na barra de marca o Sidebar.vue repinta algumas classes n-*
// com `:deep(...)`; aqui elas não são usadas nesse visual, para o ativo não ficar ilegível.
const PADRAO = {
  texto: 'text-n-slate-12',
  textoFilho: 'text-n-slate-11',
  icone: 'text-n-slate-11',
  passar: 'hover:bg-n-alpha-2 hover:text-n-slate-12',
  ativo: 'bg-n-blue-3 text-n-blue-11 font-semibold',
  iconeAtivo: 'text-n-blue-11',
  iconePai: 'text-n-blue-11',
  paiAtivo: 'font-semibold text-n-slate-12',
  paiFechadoAtivo:
    'bg-n-blue-3/70 font-semibold text-n-blue-11 hover:bg-n-blue-3',
  tituloGrupo: 'text-n-slate-11',
  linha: 'border-n-weak',
  foco: 'focus-visible:outline focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-n-brand',
  contador: 'bg-n-slate-4 text-n-slate-12 dark:bg-n-slate-5',
  contadorAtivo: 'bg-n-blue-9 text-white',
  pendencia: 'bg-n-amber-3 text-n-amber-11 ring-1 ring-inset ring-n-amber-6',
  // #3719 PR 4: a pílula do item Cotação (verde nos dias grátis, âmbar quando pede ação).
  // Contraste AA no texto de 12 px. A âmbar é cheia: pede ação e não pode pesar o mesmo que `pendencia`.
  pilulaVerde: 'bg-n-teal-3 text-n-teal-12 ring-1 ring-inset ring-n-teal-6',
  pilulaAmbar: 'bg-n-amber-9 text-n-amber-12 dark:text-n-amber-1 ring-0',
  // #3719 PR 4: o cartão "Destaque no menu".
  cartao:
    'bg-n-solid-2 dark:bg-n-solid-3 border-n-weak dark:border-n-strong shadow-sm',
  cartaoTitulo: 'text-n-slate-12',
  cartaoIcone: 'text-n-teal-11',
  cartaoTexto: 'text-n-slate-11',
  // Não compete com o botão principal da página: azul claro, não o cheio.
  cartaoBotao: 'bg-n-blue-3 text-n-blue-11 hover:bg-n-blue-4',
  cartaoFechar: 'text-n-slate-11 hover:bg-n-alpha-2 hover:text-n-slate-12',
  trilho: 'bg-n-slate-4',
  progresso: 'bg-n-brand',
  esmaecidoCima: 'bg-gradient-to-b from-n-background via-n-background/80',
  esmaecidoBaixo: 'bg-gradient-to-t from-n-background via-n-background/80',
  seta: 'text-n-slate-11 drop-shadow-[0_2px_6px_rgba(0,0,0,0.25)]',
  setaPassar: 'group-hover:text-n-slate-12 group-hover:scale-110',
};

const MARCA = {
  texto: 'text-white/90',
  textoFilho: 'text-white/75',
  icone: 'text-white/70',
  passar: 'hover:bg-white/10 hover:text-white',
  ativo:
    'bg-white text-[var(--sidebar-background-color)] font-semibold shadow-sm',
  iconeAtivo: 'text-[var(--sidebar-background-color)]',
  iconePai: 'text-white',
  paiAtivo: 'font-semibold text-white',
  paiFechadoAtivo: 'bg-white/15 font-semibold text-white hover:bg-white/20',
  tituloGrupo: 'text-white/60',
  linha: 'border-white/15',
  foco: 'focus-visible:outline focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-white',
  contador: 'bg-white/15 text-white',
  contadorAtivo: 'bg-[var(--sidebar-background-color)] text-white',
  // Conserto de contraste no escuro, encontrado de passagem no #3719 PR 4 (o mesmo da pílula âmbar).
  pendencia: 'bg-n-amber-9 text-n-amber-12 dark:text-n-amber-1 ring-0',
  pilulaVerde: 'bg-[#c6f1dd] text-[#0b4a31] ring-0',
  pilulaAmbar: 'bg-n-amber-9 text-n-amber-12 dark:text-n-amber-1 ring-0',
  cartao: 'bg-white/10 border-white/15',
  cartaoTitulo: 'text-white',
  cartaoIcone: 'text-[#c6f1dd]',
  cartaoTexto: 'text-white/80',
  cartaoBotao:
    'bg-white text-[var(--sidebar-background-color)] hover:bg-white/90',
  cartaoFechar: 'text-white/75 hover:bg-white/10 hover:text-white',
  trilho: 'bg-white/20',
  progresso: 'bg-white/80',
  esmaecidoCima:
    'bg-gradient-to-b from-[var(--sidebar-background-color)] via-[var(--sidebar-background-color)]',
  esmaecidoBaixo:
    'bg-gradient-to-t from-[var(--sidebar-background-color)] via-[var(--sidebar-background-color)]',
  seta: 'text-white/70 drop-shadow-[0_2px_6px_rgba(0,0,0,0.45)]',
  setaPassar: 'group-hover:text-white group-hover:scale-110',
};

export const temaDoMenu = comMarca => (comMarca ? MARCA : PADRAO);
