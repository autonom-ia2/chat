// A pessoa está no meio de alguma coisa nesta tela? (#4084) Quem responde é o
// que ela tocou e ainda está na tela: um campo com texto diferente do que tinha,
// uma escolha feita, ou o rascunho que a própria tela declara.
import { onBeforeUnmount, onMounted } from 'vue';

const CAMPOS = 'input, textarea, [contenteditable="true"]';
const ESCOLHAS =
  '[role="switch"], [role="checkbox"], [role="radio"], [role="combobox"]';
const TECLAS_QUE_NAO_ESCOLHEM = ['Tab', 'Shift', 'Escape'];

const valorInicial = new WeakMap();
const camposTocados = new Set();
const escolhasTocadas = new Set();
const rascunhos = new Set();

const valorDe = campo => {
  if (['checkbox', 'radio'].includes(campo.type)) return campo.checked;
  return 'value' in campo ? campo.value : campo.textContent;
};

// O que se escreve para o próprio Guia não é formulário da tela.
const daTela = (alvo, seletor) => {
  const elemento = alvo?.closest?.(seletor);
  return elemento?.closest('[data-guia-painel]') ? null : elemento;
};

const soltarOsQueSairam = () => {
  [camposTocados, escolhasTocadas].forEach(tocados =>
    tocados.forEach(elemento => {
      if (!elemento.isConnected) tocados.delete(elemento);
    })
  );
};

const antesDeDigitar = ({ target }) => {
  const campo = daTela(target, CAMPOS);
  if (campo && !valorInicial.has(campo))
    valorInicial.set(campo, valorDe(campo));
};

const aoDigitar = ({ target }) => {
  soltarOsQueSairam();
  const campo = daTela(target, CAMPOS);
  if (campo) camposTocados.add(campo);
};

const aoEscolher = evento => {
  if (TECLAS_QUE_NAO_ESCOLHEM.includes(evento.key)) return;
  const escolha = daTela(evento.target, ESCOLHAS);
  if (escolha) escolhasTocadas.add(escolha);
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

// `telaQueSai`: a raiz da tela que a pessoa está deixando. O que está nela, e o
// rascunho dela, já não seguram ninguém.
export const telaEmUso = telaQueSai => {
  soltarOsQueSairam();
  const fica = elemento => !telaQueSai?.contains(elemento);
  return (
    [...escolhasTocadas].some(fica) ||
    [...camposTocados].some(
      campo => fica(campo) && valorDe(campo) !== valorInicial.get(campo)
    ) ||
    (!telaQueSai && [...rascunhos].some(temRascunho => temRascunho()))
  );
};
