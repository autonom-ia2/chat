export const BUS_EVENTS = {
  // #935 — chegou um aviso do Guia (ActionCable `guide.aviso.created`).
  GUIDE_AVISO_CREATED: 'GUIDE_AVISO_CREATED',
  // #4086: a chave digitada na tela foi conferida, { certo }.
  GUIDE_SEGREDO_CONFERIDO: 'guide_segredo_conferido',
  VAI_ATENDER_NO_CELULAR: 'vai_atender_no_celular',
  GUIDE_PEDIDO_ANDAMENTO: 'GUIDE_PEDIDO_ANDAMENTO',
  // #4082 — o Guia anotou algo da empresa em segundo plano (ActionCable `guide.memoria.updated`).
  GUIDE_MEMORIA_UPDATED: 'GUIDE_MEMORIA_UPDATED',
  MONITOR_UPDATED: 'MONITOR_UPDATED',
  SHOW_ALERT: 'SHOW_ALERT',
  START_NEW_CONVERSATION: 'START_NEW_CONVERSATION',
  FOCUS_CUSTOM_ATTRIBUTE: 'FOCUS_CUSTOM_ATTRIBUTE',
  SCROLL_TO_MESSAGE: 'SCROLL_TO_MESSAGE',
  MESSAGE_SENT: 'MESSAGE_SENT',
  // #1988 — chegou mensagem pelo websocket (`message.created`), em qualquer conversa
  // da conta, esteja ela carregada na lista ou não (a gaveta "Enviar mensagem" ouve).
  MENSAGEM_AO_VIVO: 'MENSAGEM_AO_VIVO',
  ON_MESSAGE_LIST_SCROLL: 'ON_MESSAGE_LIST_SCROLL',
  WEBSOCKET_DISCONNECT: 'WEBSOCKET_DISCONNECT',
  WEBSOCKET_RECONNECT: 'WEBSOCKET_RECONNECT',
  WEBSOCKET_RECONNECT_COMPLETED: 'WEBSOCKET_RECONNECT_COMPLETED',
  TOGGLE_REPLY_TO_MESSAGE: 'TOGGLE_REPLY_TO_MESSAGE',
  SHOW_TOAST: 'newToastMessage',
  NEW_CONVERSATION_MODAL: 'newConversationModal',
  INSERT_INTO_RICH_EDITOR: 'insertIntoRichEditor',
  CRM_FOLLOW_UP_DUE: 'CRM_FOLLOW_UP_DUE',
  CRM_META_ADS_INSIGHTS_UPDATED: 'CRM_META_ADS_INSIGHTS_UPDATED',
  CRM_AI_USAGE_CREATED: 'CRM_AI_USAGE_CREATED',
  // Geração de e-mail por IA (assíncrona) concluída/falhou — toast global + atualização do selo.
  EMAIL_CAMPAIGN_AI_READY: 'EMAIL_CAMPAIGN_AI_READY',
  EMAIL_CAMPAIGN_AI_FAILED: 'EMAIL_CAMPAIGN_AI_FAILED',
  // Lead da Prospecção mudou no servidor (enriquecimento, WhatsApp): a tela
  // aberta troca o card e o painel sem recarregar (#678).
  PROSPECTING_LEAD_UPDATED: 'PROSPECTING_LEAD_UPDATED',
  WAHA_TRAZIDA_TERMINOU: 'WAHA_TRAZIDA_TERMINOU',
  // Emitted when a realtime card event arrives while a server-only filter
  // (responsible=bot/none, AI-pending) is active and the card cannot be
  // classified client-side; the board page refetches the active view.
  CRM_BOARD_REFETCH: 'CRM_BOARD_REFETCH',
  // Pedido para o quadro do CRM, já aberto, abrir um card (alerta do
  // agendamento, #1291). Fora do quadro vale a URL com `card_id`.
  CRM_OPEN_CARD: 'CRM_OPEN_CARD',
  MFA_STATE_CHANGED: 'MFA_STATE_CHANGED',
  // Tela inicial da caixa (#1801): um número clicado troca a aba da lista (Minhas, Sem responsável, Todas).
  TELA_INICIAL_ABA: 'TELA_INICIAL_ABA',
  // Filtros pelo link (#1883): a releitura voltou a lista longa para a primeira página; a rolagem vai ao topo.
  LISTA_DO_FILTRO_DO_LINK_NO_TOPO: 'LISTA_DO_FILTRO_DO_LINK_NO_TOPO',
  CAPTAIN_PLAYGROUND_RESPONSE: 'CAPTAIN_PLAYGROUND_RESPONSE',
  ASK_COPILOT: 'ASK_COPILOT',
};
