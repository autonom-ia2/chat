export const NOTIFICATION_TYPES_MAPPING = {
  CONVERSATION_MENTION: ['i-lucide-at-sign', 'text-n-blue-11'],
  CONVERSATION_ASSIGNMENT: ['i-lucide-chevrons-right', 'text-n-blue-11'],
  CONVERSATION_CREATION: ['i-lucide-mail-plus', 'text-n-blue-11'],
  PARTICIPATING_CONVERSATION_NEW_MESSAGE: [
    'i-lucide-message-square-plus',
    'text-n-blue-11',
  ],
  ASSIGNED_CONVERSATION_NEW_MESSAGE: [
    'i-lucide-message-square-plus',
    'text-n-blue-11',
  ],
  SLA_MISSED_FIRST_RESPONSE: ['i-lucide-heart-crack', 'text-n-ruby-11'],
  SLA_MISSED_NEXT_RESPONSE: ['i-lucide-heart-crack', 'text-n-ruby-11'],
  SLA_MISSED_RESOLUTION: ['i-lucide-heart-crack', 'text-n-ruby-11'],
  // #935 — aviso urgente do Guia da Plataforma.
  GUIDE_ALERT: ['i-lucide-bell-ring', 'text-n-amber-11'],
  // #2277 — a search by conversation ended (Campanhas › Novo público).
  CONVERSATION_AUDIENCE_READY: ['i-lucide-users-round', 'text-n-blue-11'],
  // #2898 — seguros entraram em renovação (carteira de seguros).
  CARTEIRA_RENOVACAO: ['i-lucide-shield-check', 'text-n-blue-11'],
  // #3326 — o WhatsApp de uma caixa caiu, continua fora ou voltou.
  WHATSAPP_CONEXAO: ['i-lucide-plug', 'text-n-ruby-11'],
  // #3508 — o resumo das ligações parou pela chave da OpenAI da conta.
  IA_DA_CONTA: ['i-lucide-key-round', 'text-n-amber-11'],
  // #3719 PR 4 — o último dia grátis ou a pausa do Agente de Cotação.
  COTACAO_PLANO: ['i-lucide-shield-check', 'text-n-amber-11'],
  // #3912 PR 4 — o último dia grátis ou a pausa das buscas novas da Prospecção.
  PROSPECCAO_PLANO: ['i-lucide-search', 'text-n-amber-11'],
  // #3931 — o chat do site apareceu no site.
  SITE_NO_AR: ['i-lucide-circle-check', 'text-n-teal-11'],
  // #4010 — alguém quer comprar no Direct, e o Direct que vende ficou sem ninguém respondendo.
  VENDA_NO_DIRECT: ['i-lucide-shopping-bag', 'text-n-teal-11'],
  DIRECT_PARADO: ['i-lucide-circle-pause', 'text-n-amber-11'],
  VOICE_CALL_MISSED: ['i-lucide-phone-missed', 'text-n-ruby-11'],
};
