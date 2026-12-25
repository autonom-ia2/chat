// A pessoa está no meio de alguma coisa nesta tela? (#4084) Quem responde é o
// que ela tocou e ainda está na tela: um campo com texto diferente do que tinha,
// uma escolha feita, ou o rascunho que a própria tela declara.
import { onBeforeUnmount, onMounted } from 'vue';

// Busca não é rascunho: segurar a tela por ela deixaria a lista desatualizada.
const CAMPOS = 'input:not([type="search"]), textarea, [contenteditable="true"]';
const ESCOLHAS =
  '[role="switch"], [role="checkbox"], [role="radio"], [role="combobox"]';
const TECLAS_QUE_NAO_ESCOLHEM = ['Tab', 'Shift', 'Escape'];

// Sem soltar quem saiu do documento: a tela guardada (keep-alive) volta com o
// que a pessoa deixou nela.
const valorInicial = new WeakMap();
const tocados = new WeakSet();
const rascunhos = new Set();

const valorDe = campo => {
  if (['checkbox', 'radio'].includes(campo.type)) return campo.checked;
  return 'value' in campo ? campo.value : campo.textContent;
};

// O que se escreve para o próprio Guia não é formulário da tela.
const daTela = (alvo, seletor) => {
  const elemento = alvo?.closest?.(seletor);
  return elemento?.closest('[data-guia-painel], [data-guia-na-tela]')
    ? null
    : elemento;
};

const antesDeDigitar = ({ target }) => {
  const campo = daTela(target, CAMPOS);
  if (campo && !valorInicial.has(campo))
    valorInicial.set(campo, valorDe(campo));
};

const aoDigitar = ({ target }) => {
  const campo = daTela(target, CAMPOS);
  if (!campo) return;
  // A caixa de marcar não avisa antes: o valor que tinha é o contrário do novo.
  if (campo.type === 'checkbox' && !valorInicial.has(campo))
    valorInicial.set(campo, !campo.checked);
  tocados.add(campo);
};

const aoEscolher = evento => {
  if (TECLAS_QUE_NAO_ESCOLHEM.includes(evento.key)) return;
  const escolha = daTela(evento.target, ESCOLHAS);
  if (escolha) tocados.add(escolha);
};

const EVENTOS = {
  beforeinput: antesDeDigitar,
  input: aoDigitar,
  click: aoEscolher,
  keydown: aoEscolher,
};

export const acompanharTelaEmUso = () => {
  Object.entries(EVENTOS).forEach(([nome, ouvinte]) =>
    document.addEventListener(nome, ouvinte, true)
  );
  return () =>
    Object.entries(EVENTOS).forEach(([nome, ouvinte]) =>
      document.removeEventListener(nome, ouvinte, true)
    );
};

// Para a tela em que se monta algo sem digitar (arrastar passos, por exemplo).
export const useRascunhoNaTela = temRascunho => {
  onMounted(() => rascunhos.add(temRascunho));
  onBeforeUnmount(() => rascunhos.delete(temRascunho));
};

// Ela está escrevendo neste instante, ou deixou algo pela metade na barra da voz (#4086): abrir o Guia agora levaria o
// cursor, ou o que ela escreveu. Vazio, o campo da barra já mandou o que tinha.
export const escrevendoAgora = () => {
  const daBarra = document.querySelector('[data-barra-da-voz] input');
  const { activeElement: atual } = document;
  return Boolean(
    daBarra?.value || (atual !== daBarra && atual?.matches(CAMPOS))
  );
};

const emUso = elemento =>
  tocados.has(elemento) &&
  (elemento.matches(ESCOLHAS) ||
    valorDe(elemento) !== valorInicial.get(elemento));

export const telaEmUso = () =>
  [...document.querySelectorAll(`${CAMPOS}, ${ESCOLHAS}`)].some(emUso) ||
  [...rascunhos].some(temRascunho => temRascunho());
