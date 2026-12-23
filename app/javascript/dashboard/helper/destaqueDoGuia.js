// Guia da Plataforma: acha na tela o elemento de um destaque ("é aqui", #4084).
//
// O próprio elemento diz o nome dele, então trocar o rótulo, o ícone ou o idioma
// não quebra o destaque:
//   data-guia="crm-new-pipeline"        é aqui
//   data-guia-abre="crm-new-pipeline"   ele aparece depois de tocar aqui (menu,
//                                       parte recolhida); aceita vários nomes
//
// O nome é o do campo `highlight` de `lib/operator_guide/porques.md` e o do
// `alvo_destaque` de `config/onboarding/trilha.yml`. O teste
// `specs/destaqueDoGuia.spec.js` acusa nome sem elemento e elemento sem nome.
const isVisible = el => {
  if (el.offsetParent === null || el.getClientRects().length === 0) {
    return false;
  }
  const { visibility, opacity } = getComputedStyle(el);
  return visibility !== 'hidden' && opacity !== '0';
};

const acharMarcado = (atributo, nome) =>
  Array.from(document.querySelectorAll(`[${atributo}]`)).find(
    el => el.getAttribute(atributo).split(' ').includes(nome) && isVisible(el)
  );

// { elemento, abre }: `abre` quando é o botão que mostra o elemento de verdade.
export const acharDestaque = (nome, { soOElemento = false } = {}) => {
  const elemento = acharMarcado('data-guia', nome);
  if (elemento) return { elemento, abre: false };
  const botao = !soOElemento && acharMarcado('data-guia-abre', nome);
  return botao ? { elemento: botao, abre: true } : null;
};
