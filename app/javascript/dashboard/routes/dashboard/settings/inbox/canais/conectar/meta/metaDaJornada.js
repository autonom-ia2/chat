// #3911 — o que a jornada do Instagram e do Facebook precisa saber fora das telas: o que a volta do login quer dizer, e o
// perfil do canal como a pessoa o conhece (o @ do Instagram ou o nome da Página).
import { chaveDoCanal } from '../jornada';

// A volta do login do Instagram com erro chega em Adicionar canal › Instagram com `error_type` e `code` no endereço
// (`Instagram::CallbacksController#redirect_to_error_page`). Cada caso vira o estado da tela:
// - limite de canais do plano (402);
// - a pessoa tocou em Cancelar ou recusou (`authorization_error`);
// - a conta não tem o canal liberado ou a criação está pausada (`forbidden`);
// - o resto (o Instagram não confirmou: perfil pessoal, permissão desmarcada, a Meta fora): "não confirmou".
const LIMITE = ['LimitExceeded', 'CustomExceptions::Inbox::LimitExceeded'];
export const estadoDaVolta = ({ errorType, code } = {}) => {
  if (!errorType && !code) return '';
  if (String(code) === '402' || LIMITE.includes(errorType)) return 'limite';
  if (errorType === 'authorization_error') return 'saiu';
  if (errorType === 'forbidden') return 'fora';
  return 'nao-confirmou';
};

// O pedido do endereço do Instagram recusado pelo servidor: `forbidden` é a criação pausada ou o canal não liberado; o
// resto (internet, Meta fora) é "não abriu".
export const estadoDoPedido = erro =>
  erro?.response?.data?.error_code === 'forbidden' ? 'fora' : 'nao-abriu';

// O perfil do canal: o @ do Instagram (o servidor guarda o nome de usuário em `provider_name` e no nome do canal).
export const perfilDoInstagram = caixa => {
  const usuario = caixa?.provider_name || caixa?.name || '';
  if (!usuario) return '';
  return usuario.startsWith('@') ? usuario : `@${usuario}`;
};

// O que muda entre o Instagram e o Facebook nas telas que servem aos dois (Quem atende, a troca do perfil errado e o
// Pronto): de onde vêm os textos, o símbolo e o nome do perfil ou da Página. Nulo nos outros canais.
const DA_META = {
  instagram: {
    textos: 'CONECTAR_META.INSTAGRAM',
    icone: 'i-ri-instagram-line',
    nome: perfilDoInstagram,
  },
  facebook: {
    textos: 'CONECTAR_META.FACEBOOK',
    icone: 'i-ri-facebook-circle-fill',
    nome: caixa => caixa.name || '',
  },
};
export const canalDaMeta = caixa => {
  const chave = chaveDoCanal(caixa);
  const canal = DA_META[chave];
  if (!canal) return null;
  const { textos, icone, nome } = canal;
  return { chave, textos, icone, perfil: nome(caixa) };
};

// Tira sinais de volta (`error_type`, `ja_era_canal`…) do endereço sem passar pelo roteador: a página de configurações
// remonta a cada mudança no endereço, e a frase sumiria antes de ser lida. O `current` do estado acompanha, para o
// roteador continuar sabendo onde está.
export const tirarDoEndereco = nomes => {
  const endereco = new URL(window.location.href);
  nomes.forEach(nome => endereco.searchParams.delete(nome));
  const caminho = `${endereco.pathname}${endereco.search}${endereco.hash}`;
  window.history.replaceState(
    { ...window.history.state, current: caminho },
    '',
    caminho
  );
};
