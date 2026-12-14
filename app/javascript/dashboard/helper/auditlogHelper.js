// Chaves de tradução, não texto — quem exibe a frase (generateLogText, em
// Index.vue) resolve cada uma com t() antes de montar a frase. Guardar o
// texto em inglês aqui era a causa raiz da frase sair "metade em inglês"
// (#644): o template já era traduzido, mas esses valores entravam crus.
const roleMapping = {
  0: 'AUDIT_LOGS.ROLES.AGENT',
  1: 'AUDIT_LOGS.ROLES.ADMINISTRATOR',
};

const availabilityMapping = {
  0: 'AUDIT_LOGS.AVAILABILITY_STATUSES.ONLINE',
  1: 'AUDIT_LOGS.AVAILABILITY_STATUSES.OFFLINE',
  2: 'AUDIT_LOGS.AVAILABILITY_STATUSES.BUSY',
};

const fieldNameMapping = {
  role: 'AUDIT_LOGS.FIELDS.ROLE',
  availability: 'AUDIT_LOGS.FIELDS.AVAILABILITY',
};

const translationKeys = {
  'automationrule:create': `AUDIT_LOGS.AUTOMATION_RULE.ADD`,
  'automationrule:update': `AUDIT_LOGS.AUTOMATION_RULE.EDIT`,
  'automationrule:destroy': `AUDIT_LOGS.AUTOMATION_RULE.DELETE`,
  'webhook:create': `AUDIT_LOGS.WEBHOOK.ADD`,
  'webhook:update': `AUDIT_LOGS.WEBHOOK.EDIT`,
  'webhook:destroy': `AUDIT_LOGS.WEBHOOK.DELETE`,
  'inbox:create': `AUDIT_LOGS.INBOX.ADD`,
  'inbox:update': `AUDIT_LOGS.INBOX.EDIT`,
  'inbox:destroy': `AUDIT_LOGS.INBOX.DELETE`,
  'user:sign_in': `AUDIT_LOGS.USER_ACTION.SIGN_IN`,
  'user:sign_out': `AUDIT_LOGS.USER_ACTION.SIGN_OUT`,
  'team:create': `AUDIT_LOGS.TEAM.ADD`,
  'team:update': `AUDIT_LOGS.TEAM.EDIT`,
  'team:destroy': `AUDIT_LOGS.TEAM.DELETE`,
  'macro:create': `AUDIT_LOGS.MACRO.ADD`,
  'macro:update': `AUDIT_LOGS.MACRO.EDIT`,
  'macro:destroy': `AUDIT_LOGS.MACRO.DELETE`,
  'accountuser:create': `AUDIT_LOGS.ACCOUNT_USER.ADD`,
  'accountuser:update:self': `AUDIT_LOGS.ACCOUNT_USER.EDIT.SELF`,
  'accountuser:update:other': `AUDIT_LOGS.ACCOUNT_USER.EDIT.OTHER`,
  'accountuser:update:deleted': `AUDIT_LOGS.ACCOUNT_USER.EDIT.DELETED`,
  'inboxmember:create': `AUDIT_LOGS.INBOX_MEMBER.ADD`,
  'inboxmember:destroy': `AUDIT_LOGS.INBOX_MEMBER.REMOVE`,
  'teammember:create': `AUDIT_LOGS.TEAM_MEMBER.ADD`,
  'teammember:destroy': `AUDIT_LOGS.TEAM_MEMBER.REMOVE`,
  'account:update': `AUDIT_LOGS.ACCOUNT.EDIT`,
  'conversation:destroy': `AUDIT_LOGS.CONVERSATION.DELETE`,
  // Ação feita pelo Guia da Plataforma, depois da confirmação na tela (#536).
  'account:guide_action': `AUDIT_LOGS.GUIDE.ACTION`,
  // Ação feita por uma automação da Automação livre, em nome de quem a ligou (#2459, F3.9).
  'account:automacao_action': `AUDIT_LOGS.AUTOMACAO.ACTION`,
  // Ação feita por um app conectado pelo MCP (Em d.ia, Claude, ChatGPT), em nome de quem conectou (#3106).
  'account:mcp_action': `AUDIT_LOGS.MCP.ACTION`,
  'message:destroy': `AUDIT_LOGS.MESSAGE.DELETE`,
  // Excluir de vez no CRM (#2096): uma frase por alvo; o contato tem uma para cada escolha dos cards.
  'account:crm_hard_delete:cards': `AUDIT_LOGS.CRM_EXCLUIR.CARDS`,
  'account:crm_hard_delete:funil': `AUDIT_LOGS.CRM_EXCLUIR.FUNIL`,
  'account:crm_hard_delete:contato:delete': `AUDIT_LOGS.CRM_EXCLUIR.CONTATO_APAGANDO`,
  'account:crm_hard_delete:contato:keep': `AUDIT_LOGS.CRM_EXCLUIR.CONTATO_MANTENDO`,
  // #2143: o contato sem card nem reunião que levou só leads da Prospecção.
  'account:crm_hard_delete:contato:leads': `AUDIT_LOGS.CRM_EXCLUIR.CONTATO_LEADS`,
  // Com reunião cancelada; e, delas, alguma só no sistema (agenda fora de alcance). Sem reunião, a frase não fala dela.
  'account:crm_hard_delete:contato:keep:reunioes': `AUDIT_LOGS.CRM_EXCLUIR.CONTATO_MANTENDO_REUNIOES`,
  'account:crm_hard_delete:contato:keep:reunioes_so_aqui': `AUDIT_LOGS.CRM_EXCLUIR.CONTATO_MANTENDO_REUNIOES_SO_AQUI`,
  'account:crm_hard_delete_failed:funil': `AUDIT_LOGS.CRM_EXCLUIR.FUNIL_FALHOU`,
  'account:crm_hard_delete_failed:contato': `AUDIT_LOGS.CRM_EXCLUIR.CONTATO_FALHOU`,
  // Pausar ou ativar um anúncio na Meta pelo painel de Anúncios (#2161).
  'account:meta_ads_ad_status:PAUSED': `AUDIT_LOGS.META_ADS.PAUSED`,
  'account:meta_ads_ad_status:ACTIVE': `AUDIT_LOGS.META_ADS.ACTIVE`,
  // Ouvir ao vivo uma ligação pela página Ligações (#3890): a frase diz quem atendia (pessoa ou agente de IA) e, sem
  // ninguém registrado, sai sem o parêntese. A saída diz quanto tempo a pessoa ouviu.
  'call:listen:pessoa': `AUDIT_LOGS.CALL.LISTEN`,
  'call:listen:agente_ia': `AUDIT_LOGS.CALL.LISTEN_IA`,
  'call:listen': `AUDIT_LOGS.CALL.LISTEN_SEM_ATENDENTE`,
  'call:listen_end': `AUDIT_LOGS.CALL.LISTEN_END`,
};

// Por que o job do funil desistiu (Crm::ExclusaoDefinitiva::Mudou e o job): o código vira frase; código novo cai na
// frase geral, em vez de aparecer cru.
const crmExcluirMotivos = {
  not_archived: 'AUDIT_LOGS.CRM_EXCLUIR.MOTIVOS.NOT_ARCHIVED',
  cards_changed: 'AUDIT_LOGS.CRM_EXCLUIR.MOTIVOS.CARDS_CHANGED',
  pipeline_has_cards: 'AUDIT_LOGS.CRM_EXCLUIR.MOTIVOS.CARDS_CHANGED',
  target_unavailable: 'AUDIT_LOGS.CRM_EXCLUIR.MOTIVOS.TARGET_UNAVAILABLE',
  already_deleted: 'AUDIT_LOGS.CRM_EXCLUIR.MOTIVOS.ALREADY_DELETED',
  meeting_cancel_failed: 'AUDIT_LOGS.CRM_EXCLUIR.MOTIVOS.MEETING_CANCEL_FAILED',
};

const CRM_EXCLUIR_ACOES = ['crm_hard_delete', 'crm_hard_delete_failed'];

// Exclusão de contato mantendo os cards (#2096): só fala das reuniões quando alguma foi cancelada.
const sufixoDasReunioes = mudancas => {
  if (mudancas.modo !== 'keep' || !mudancas.reunioes_canceladas) return '';
  return mudancas.reunioes_so_aqui ? ':reunioes_so_aqui' : ':reunioes';
};

const ACOES_DE_ESCUTA = ['listen', 'listen_end'];

// Segundos em minutos:segundos (125 → "2:05"), como o relógio da ligação.
const minutosESegundos = segundos => {
  const total = Math.max(Number(segundos) || 0, 0);
  const resto = String(total % 60).padStart(2, '0');
  return `${Math.floor(total / 60)}:${resto}`;
};

// Quem atendia a ligação ouvida: sem nome registrado, a frase não fala dele; o que não for agente de IA é pessoa.
const sufixoDeQuemAtende = mudancas => {
  if (!mudancas.atende) return '';
  return mudancas.atende_tipo === 'agente_ia' ? ':agente_ia' : ':pessoa';
};

function extractAttrChange(attrChange) {
  if (Array.isArray(attrChange)) {
    return attrChange[attrChange.length - 1];
  }
  return attrChange;
}

export function extractChangedAccountUserValues(auditedChanges) {
  let changes = [];
  let values = [];

  // Check roles
  if (auditedChanges.role && auditedChanges.role.length) {
    changes.push(fieldNameMapping.role);
    values.push(roleMapping[extractAttrChange(auditedChanges.role)]);
  }

  // Check availability
  if (auditedChanges.availability && auditedChanges.availability.length) {
    changes.push(fieldNameMapping.availability);
    values.push(
      availabilityMapping[extractAttrChange(auditedChanges.availability)]
    );
  }

  return { changes, values };
}

function getAgentName(userId, agentList) {
  if (userId === null) {
    return 'System';
  }

  const agentName = agentList.find(agent => agent.id === userId)?.name;

  // If agent does not exist(removed/deleted), return userId
  return agentName || userId;
}

function handleAccountUserCreate(auditLogItem, translationPayload, agentList) {
  translationPayload.invitee = getAgentName(
    auditLogItem.audited_changes.user_id,
    agentList
  );

  const roleKey = auditLogItem.audited_changes.role;
  // 'AUDIT_LOGS.ROLES.UNKNOWN' como fallback se vier uma chave não reconhecida
  translationPayload.role = roleMapping[roleKey] || 'AUDIT_LOGS.ROLES.UNKNOWN';

  return translationPayload;
}

function handleAccountUserUpdate(auditLogItem, translationPayload, agentList) {
  if (auditLogItem.user_id !== auditLogItem.auditable?.user_id) {
    translationPayload.user = getAgentName(
      auditLogItem.auditable?.user_id,
      agentList
    );
  }

  const accountUserChanges = extractChangedAccountUserValues(
    auditLogItem.audited_changes
  );
  if (accountUserChanges) {
    translationPayload.attributes = accountUserChanges.changes;
    translationPayload.values = accountUserChanges.values;
  }
  return translationPayload;
}

function setUserInPayload(auditLogItem, translationPayload, agentList) {
  const userIdChange = auditLogItem.audited_changes.user_id;
  if (userIdChange && userIdChange !== undefined) {
    translationPayload.user = getAgentName(userIdChange, agentList);
  }
  return translationPayload;
}

function setTeamIdInPayload(auditLogItem, translationPayload) {
  if (auditLogItem.audited_changes.team_id) {
    translationPayload.team_id = auditLogItem.audited_changes.team_id;
  }
  return translationPayload;
}

function setInboxIdInPayload(auditLogItem, translationPayload) {
  if (auditLogItem.audited_changes.inbox_id) {
    translationPayload.inbox_id = auditLogItem.audited_changes.inbox_id;
  }
  return translationPayload;
}

function handleInboxTeamMember(auditLogItem, translationPayload, agentList) {
  if (auditLogItem.audited_changes) {
    translationPayload = setUserInPayload(
      auditLogItem,
      translationPayload,
      agentList
    );
    translationPayload = setTeamIdInPayload(auditLogItem, translationPayload);
    translationPayload = setInboxIdInPayload(auditLogItem, translationPayload);
  }
  return translationPayload;
}

function handleAccountUser(
  auditLogItem,
  translationPayload,
  agentList,
  action
) {
  if (action === 'create') {
    return handleAccountUserCreate(auditLogItem, translationPayload, agentList);
  }

  if (action === 'update') {
    return handleAccountUserUpdate(auditLogItem, translationPayload, agentList);
  }

  return translationPayload;
}

export function generateTranslationPayload(auditLogItem, agentList) {
  let translationPayload = {
    agentName: getAgentName(auditLogItem.user_id, agentList),
    id: auditLogItem.auditable_id,
  };

  const auditableType = auditLogItem.auditable_type.toLowerCase();
  const action = auditLogItem.action.toLowerCase();

  if (auditableType === 'conversation' && action === 'destroy') {
    translationPayload.id =
      auditLogItem.audited_changes?.display_id || auditLogItem.auditable_id;
  }

  if (auditableType === 'message' && action === 'destroy') {
    translationPayload.conversationId =
      auditLogItem.audited_changes?.display_id;
  }

  // A frase que a pessoa leu e confirmou no cartão do Guia — é ela que diz o
  // que mudou, em português, sem rota nem jargão.
  if (auditableType === 'account' && action === 'guide_action') {
    translationPayload.frase = auditLogItem.audited_changes?.frase || '';
  }

  // A automação diz o passo (a frase dele) e o número dela, para achar qual foi.
  if (auditableType === 'account' && action === 'automacao_action') {
    translationPayload.frase = auditLogItem.audited_changes?.frase || '';
    translationPayload.automacaoId =
      auditLogItem.audited_changes?.automacao_id ?? '';
  }

  // O app conectado diz o passo (a frase dele) e o próprio nome (#3106).
  if (auditableType === 'account' && action === 'mcp_action') {
    translationPayload.frase = auditLogItem.audited_changes?.frase || '';
    translationPayload.app = auditLogItem.audited_changes?.app || '';
  }

  // Só ids e contagens: o que foi apagado não volta pela Auditoria (#2096).
  if (auditableType === 'account' && CRM_EXCLUIR_ACOES.includes(action)) {
    const mudancas = auditLogItem.audited_changes || {};
    translationPayload.cardsApagados = mudancas.cards_apagados ?? 0;
    translationPayload.cardsMovidos = mudancas.cards_movidos ?? 0;
    translationPayload.cardsMantidos = mudancas.cards_mantidos ?? 0;
    translationPayload.reunioesCanceladas = mudancas.reunioes_canceladas ?? 0;
    translationPayload.reunioesSoAqui = mudancas.reunioes_so_aqui ?? 0;
    translationPayload.pipelineId = mudancas.pipeline_id ?? '';
    translationPayload.contactId = mudancas.contact_id ?? '';
    translationPayload.leadsApagados = mudancas.leads_apagados ?? 0;
    translationPayload.leadsMinimizados = mudancas.leads_minimizados ?? 0;
    if (action === 'crm_hard_delete_failed')
      translationPayload.motivo =
        crmExcluirMotivos[mudancas.motivo] ||
        'AUDIT_LOGS.CRM_EXCLUIR.MOTIVOS.OUTRO';
  }

  if (auditableType === 'account' && action === 'meta_ads_ad_status') {
    const mudancas = auditLogItem.audited_changes || {};
    translationPayload.adId = mudancas.ad_id ?? '';
    translationPayload.adName = mudancas.ad_name || mudancas.ad_id || '';
  }

  // Escuta ao vivo (#3890): o número da conversa, quem atendia e, na saída, quanto tempo ouviu.
  if (auditableType === 'call' && ACOES_DE_ESCUTA.includes(action)) {
    const mudancas = auditLogItem.audited_changes || {};
    translationPayload.conversationId = mudancas.display_id ?? '';
    if (action === 'listen')
      translationPayload.atendente = mudancas.atende || '';
    if (action === 'listen_end')
      translationPayload.duracao = minutosESegundos(mudancas.duracao);
  }

  if (auditableType === 'accountuser') {
    translationPayload = handleAccountUser(
      auditLogItem,
      translationPayload,
      agentList,
      action
    );
  }

  if (auditableType === 'inboxmember' || auditableType === 'teammember') {
    translationPayload = handleInboxTeamMember(
      auditLogItem,
      translationPayload,
      agentList
    );
  }

  return translationPayload;
}

function getAccountUserUpdateSuffix(auditLogItem) {
  if (auditLogItem.auditable === null) {
    // If the user is deleted, we don't need to check if the user is the same as the auditLogItem.user_id
    // Else we can use the deleted translation key
    // It doesn't need the agent name
    return ':deleted';
  }
  return auditLogItem.user_id === auditLogItem.auditable.user_id
    ? ':self'
    : ':other';
}

// payload.role/attributes/values chegam como chaves de i18n (ver
// roleMapping/availabilityMapping/fieldNameMapping acima), não como texto —
// resolve cada uma com t() antes de montar a frase. Guardar o texto em
// inglês nesses campos era a causa raiz da frase sair "metade em inglês"
// (#644): o template já era traduzido, mas os valores entravam crus.
export const translateLogPayload = (payload, t) => {
  const translateKey = key => (key ? t(key) : key);
  const translateAndJoin = value => {
    if (!Array.isArray(value)) return translateKey(value);
    return value.map(item => translateKey(item)).join(', ');
  };

  return {
    ...payload,
    role: translateKey(payload.role),
    attributes: translateAndJoin(payload.attributes),
    values: translateAndJoin(payload.values),
    motivo: translateKey(payload.motivo),
  };
};

export const generateLogActionKey = auditLogItem => {
  const auditableType = auditLogItem.auditable_type.toLowerCase();
  const action = auditLogItem.action.toLowerCase();
  let logActionKey = `${auditableType}:${action}`;

  if (auditableType === 'accountuser' && action === 'update') {
    logActionKey += getAccountUserUpdateSuffix(auditLogItem);
  }

  if (auditableType === 'account' && CRM_EXCLUIR_ACOES.includes(action)) {
    const mudancas = auditLogItem.audited_changes || {};
    logActionKey += `:${mudancas.alvo}`;
    if (mudancas.alvo === 'contato' && action === 'crm_hard_delete')
      logActionKey += `:${mudancas.modo}${sufixoDasReunioes(mudancas)}`;
  }

  if (auditableType === 'account' && action === 'meta_ads_ad_status') {
    logActionKey += `:${auditLogItem.audited_changes?.status}`;
  }

  if (auditableType === 'call' && action === 'listen') {
    logActionKey += sufixoDeQuemAtende(auditLogItem.audited_changes || {});
  }

  return translationKeys[logActionKey] || '';
};

export const EVENT_TYPE_GROUPS = [
  { key: 'ACCESS', types: [{ value: 'User', key: 'SIGN_IN_OUT' }] },
  {
    key: 'AGENTS_TEAMS',
    types: [
      { value: 'AccountUser', key: 'AGENTS' },
      { value: 'Team', key: 'TEAMS' },
      { value: 'TeamMember', key: 'TEAM_MEMBERS' },
      { value: 'InboxMember', key: 'INBOX_MEMBERS' },
    ],
  },
  {
    key: 'CONFIGURATION',
    types: [
      { value: 'Account', key: 'ACCOUNT' },
      { value: 'Inbox', key: 'INBOXES' },
      { value: 'Webhook', key: 'WEBHOOKS' },
      { value: 'AutomationRule', key: 'AUTOMATION_RULES' },
      { value: 'Macro', key: 'MACROS' },
    ],
  },
  {
    key: 'CONVERSATIONS',
    types: [
      { value: 'Conversation', key: 'CONVERSATION_DELETIONS' },
      { value: 'Message', key: 'MESSAGE_DELETIONS' },
      // #3890: quem ouviu ao vivo uma ligação, e por quanto tempo.
      { value: 'Call', key: 'CALL_LISTENS' },
    ],
  },
];

const SUPPORTED_TYPES = EVENT_TYPE_GROUPS.flatMap(({ types }) =>
  types.map(({ value }) => value)
);
const SORT_ORDERS = ['asc', 'desc'];

export const auditLogFiltersFromQuery = (query = {}) => {
  const filters = { page: Number(query.page) || 1 };

  if (query.q) filters.q = query.q;
  if (SUPPORTED_TYPES.includes(query.type)) filters.types = [query.type];
  if (SORT_ORDERS.includes(query.sort)) filters.sort = query.sort;

  const since = Number(query.since);
  const until = Number(query.until);
  if (since > 0 && until > 0) {
    filters.since = since;
    filters.until = until;
  }

  return filters;
};

export const buildAuditLogRouteQuery = (query = {}) =>
  Object.fromEntries(
    Object.entries(query).filter(
      ([, value]) => value !== undefined && value !== ''
    )
  );
