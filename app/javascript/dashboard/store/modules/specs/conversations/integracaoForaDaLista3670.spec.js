import getters from '../../conversations/getters';

// #3670: a conversa "Integração WhatsApp" do conector WAHA chega ao store ao vivo e pelo link direto, mas não entra em
// nenhuma lista. Continua no store para quem a abre pelo link.
describe('conversa do conector do WhatsApp fora da lista', () => {
  const integracao = {
    id: 85,
    status: 'open',
    meta: {
      sender: { id: 9, identifier: 'whatsapp.integration' },
      assignee: { id: 1 },
      assignee_type: 'User',
    },
    labels: [],
  };
  const cliente = {
    id: 86,
    status: 'open',
    meta: {
      sender: { id: 10, identifier: 'whatsapp.integration.2' },
      assignee: { id: 1 },
      assignee_type: 'User',
    },
    labels: [],
  };
  const semDono = {
    ...integracao,
    meta: { sender: integracao.meta.sender },
  };
  const rootGetters = {
    getCurrentUser: {
      id: 1,
      accounts: [{ id: 1, role: 'administrator', permissions: [] }],
    },
    getCurrentAccountId: 1,
    'conversationWatchers/getByConversationId': () => undefined,
    'accounts/getAccount': () => ({}),
  };
  const state = {
    allConversations: [integracao, cliente],
    appliedFilters: [],
    chatSortFilter: 'last_activity_at_desc',
  };
  const ids = lista => lista.map(c => c.id);
  const filtros = { status: 'open' };

  it('fica fora de Minhas, Todas e Participando', () => {
    expect(
      ids(getters.getMineChats(state, {}, {}, rootGetters)(filtros))
    ).toEqual([86]);
    expect(
      ids(getters.getAllStatusChats(state, {}, {}, rootGetters)(filtros))
    ).toEqual([86]);
    expect(
      ids(getters.getParticipatingChats(state, {}, {}, rootGetters)(filtros))
    ).toEqual([86]);
  });

  it('fica fora de Não atribuídas', () => {
    const comSemDono = { allConversations: [semDono] };
    expect(getters.getUnAssignedChats(comSemDono)(filtros)).toEqual([]);
  });

  it('fica fora dos filtros avançados e das pastas', () => {
    expect(
      ids(getters.getFilteredConversations(state, {}, {}, rootGetters))
    ).toEqual([86]);
  });

  it('continua no store para quem abre pelo link direto', () => {
    expect(getters.getConversationById(state)(85)).toBe(integracao);
    expect(getters.getSelectedChat({ ...state, selectedChatId: 85 })).toBe(
      integracao
    );
  });
});
