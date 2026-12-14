// #3669 — o veredito da Meta sobre o WhatsApp oficial, a partir do que a aba "Saúde da conta" já busca
// (`InboxHealthAPI.getHealthStatus`). Os ~20 campos de antes viram uma frase (decisão 5A); os campos continuam em
// "Detalhes da Meta", recolhido.
export const VEREDITOS = {
  CARREGANDO: 'carregando',
  // O acesso do canal à Meta não vale mais (token): a chave se troca em Mais ajustes.
  ACESSO: 'acesso',
  // A Meta não respondeu: não dá para dizer como está o número.
  SEM_RESPOSTA: 'sem_resposta',
  // A Meta restringiu, baniu, desconectou ou recusou o número (#3669, A3).
  NUMERO: 'numero',
  // A Meta não manda as mensagens deste número para cá: o endereço de recebimento não está registrado (#3669, A3).
  WEBHOOK: 'webhook',
  QUALIDADE: 'qualidade',
  EM_ANALISE: 'em_analise',
  BOM: 'bom',
};

const QUALIDADE_EM_ALERTA = ['YELLOW', 'RED'];

// Quantos clientes o número pode começar a atender por dia, em cada nível da Meta. Ilimitado não tem número.
const LIMITE_POR_DIA = {
  TIER_250: 250,
  TIER_1000: 1000,
  TIER_1K: 1000,
  TIER_2K: 2000,
  TIER_10K: 10000,
  TIER_100K: 100000,
};

export const limitePorDia = nivel => {
  if (nivel === 'TIER_UNLIMITED') return Infinity;
  return LIMITE_POR_DIA[nivel] || null;
};

// Os status do número que a saúde do oficial pinta de vermelho (AccountHealth, STATUS_COLORS).
const NUMERO_COM_PROBLEMA = [
  'RESTRICTED',
  'BANNED',
  'DISCONNECTED',
  'REJECTED',
  'DECLINED',
];

export const numeroComProblema = dados =>
  NUMERO_COM_PROBLEMA.includes(dados?.status);

// O endereço que a Meta usa para mandar as mensagens não é o nosso. Sem a informação (undefined), não afirma nada;
// null quer dizer que a Meta não tem endereço registrado.
export const webhookComProblema = dados => {
  const webhook = dados?.webhook_configuration;
  if (webhook === undefined) return false;
  const endereco =
    webhook?.phone_number ||
    webhook?.whatsapp_business_account ||
    webhook?.application;
  return endereco !== dados.expected_webhook_url;
};

export const vereditoDaMeta = ({ dados, erro, carregando }) => {
  if (erro) {
    return erro.type === 'authorization'
      ? VEREDITOS.ACESSO
      : VEREDITOS.SEM_RESPOSTA;
  }
  if (!dados) return carregando ? VEREDITOS.CARREGANDO : null;
  if (numeroComProblema(dados)) return VEREDITOS.NUMERO;
  if (webhookComProblema(dados)) return VEREDITOS.WEBHOOK;
  if (QUALIDADE_EM_ALERTA.includes(dados.quality_rating)) {
    return VEREDITOS.QUALIDADE;
  }
  if (dados.name_status === 'PENDING_REVIEW') return VEREDITOS.EM_ANALISE;
  return VEREDITOS.BOM;
};
