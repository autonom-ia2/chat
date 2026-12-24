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
  // Gaveta fechada (o menu do celular): está montada, mas fora da tela.
  if (el.closest('[inert]')) return false;
  const { visibility, opacity } = getComputedStyle(el);
  return visibility !== 'hidden' && opacity !== '0';
};

const marcados = (atributo, nome) =>
  Array.from(document.querySelectorAll(`[${atributo}]`)).filter(
    el => el.getAttribute(atributo).split(' ').includes(nome) && isVisible(el)
  );

// Os botões à vista que levam ao elemento escondido. Se ele mora no menu
// fechado do celular, é o botão do menu.
export const MENU_DO_CELULAR = 'menu-do-celular';
export const botoesQueAbrem = nome => {
  const noMenuFechado = document.querySelector(
    `[inert] [data-guia~="${nome}"]`
  );
  return [
    ...marcados('data-guia-abre', nome),
    ...(noMenuFechado ? marcados('data-guia-abre', MENU_DO_CELULAR) : []),
  ];
};

// { elemento, abre }: `abre` quando é o botão que mostra o elemento de verdade.
// `jaVistos`: os botões que já estavam na tela quando a pessoa tocou num deles.
export const acharDestaque = (nome, jaVistos = []) => {
  const [elemento] = marcados('data-guia', nome);
  if (elemento) return { elemento, abre: false };
  const botao = botoesQueAbrem(nome).find(el => !jaVistos.includes(el));
  return botao ? { elemento: botao, abre: true } : null;
};
