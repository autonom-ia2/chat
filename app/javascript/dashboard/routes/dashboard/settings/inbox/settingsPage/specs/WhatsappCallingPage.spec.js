import { mount, flushPromises } from '@vue/test-utils';
import WhatsappCallingPage from '../WhatsappCallingPage.vue';
import CallBusinessHours from '../calls/CallBusinessHours.vue';
import CallAfterCall from '../calls/CallAfterCall.vue';
import CallSettingsOption from '../calls/CallSettingsOption.vue';
import InboxesAPI from 'dashboard/api/inboxes';

const { dispatch, alert, rota, push } = vi.hoisted(() => ({
  dispatch: vi.fn(),
  alert: vi.fn(),
  rota: { params: { accountId: 1 }, query: {} },
  push: vi.fn(),
}));

vi.mock('vue-router', () => ({
  useRoute: () => rota,
  useRouter: () => ({ push }),
}));

vi.mock('vuex', async importOriginal => ({
  ...(await importOriginal()),
  useStore: () => ({ dispatch }),
}));
vi.mock('dashboard/composables', () => ({ useAlert: alert }));
vi.mock('dashboard/api/inboxes', () => ({
  default: {
    setInboundCalls: vi.fn(),
    setCallRouting: vi.fn(),
    setCallRecording: vi.fn(),
    setWhatsappCallbackPermission: vi.fn(),
    enableWhatsappCalling: vi.fn(),
    disableWhatsappCalling: vi.fn(),
    getWhatsappCallHours: vi.fn(),
    applyWhatsappCallHours: vi.fn(),
  },
}));

const inbox = {
  id: 52,
  inbound_calls_enabled: true,
  ring_strategy: 'simultaneous',
  ring_step_seconds: 20,
  assignee_rings_first: true,
  business_hours_calls_enabled: false,
  working_hours_enabled: true,
  timezone: 'America/Los_Angeles',
  working_hours: [
    {
      day_of_week: 1,
      closed_all_day: false,
      open_all_day: false,
      open_hour: 9,
      open_minutes: 0,
      close_hour: 17,
      close_minutes: 0,
    },
  ],
  call_cooldown_seconds: 0,
  recording_enabled: true,
  transcription_enabled: true,
  provider_config: { calling_enabled: true, call_permission_request_body: '' },
};

const mountPage = (overrides = {}) =>
  mount(WhatsappCallingPage, {
    props: { inbox: { ...inbox, ...overrides } },
    global: { stubs: { Icon: true, Spinner: true, PedirAjudaAEquipe: true } },
  });

const saveButton = wrapper => wrapper.findAll('button').at(-1);

describe('WhatsappCallingPage', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    rota.query = {};
    Object.values(InboxesAPI).forEach(fn => fn.mockResolvedValue({}));
    dispatch.mockResolvedValue({});
  });

  // Fork (upgrade 4.20.3, #3617): the missed-call message of upstream #16716 stays off this page.
  it('shows no greeting or missed-call message, which WhatsApp calls cannot play', () => {
    const wrapper = mountPage({
      provider_config: {
        calling_enabled: true,
        missed_call_message_enabled: true,
        missed_call_message: 'Reply here',
      },
    });

    expect(wrapper.find('#call-greeting-52').exists()).toBe(false);
    expect(wrapper.find('#call-missed-message-52').exists()).toBe(false);
    expect(wrapper.text()).not.toContain(
      'INBOX_MGMT.CALL_SETTINGS.UNANSWERED.WHATSAPP_SEND'
    );
  });

  it('saves asking callers for permission to call back after the other settings, so they cannot undo it', async () => {
    const order = [];
    dispatch.mockImplementation(async () => order.push('updateInbox'));
    InboxesAPI.setWhatsappCallbackPermission.mockImplementation(async () =>
      order.push('callbackPermission')
    );
    const wrapper = mountPage({
      provider_config: {
        calling_enabled: true,
        callback_permission_enabled: true,
      },
    });
    const option = label =>
      wrapper
        .findAllComponents(CallSettingsOption)
        .find(
          component =>
            component.props('label') === `INBOX_MGMT.CALL_SETTINGS.${label}`
        );

    expect(
      option('CALLING_CUSTOMERS.CALLBACK_PERMISSION').find('input').element
        .checked
    ).toBe(true);

    await option('CALLING_CUSTOMERS.CALLBACK_PERMISSION')
      .find('input')
      .setValue(false);
    // Fork (#3617): the missed-call message is off this page, so the permission message changes provider_config.
    await wrapper.find('#call-permission-request-52').setValue('Can we call?');
    await saveButton(wrapper).trigger('click');
    await flushPromises();

    expect(InboxesAPI.setWhatsappCallbackPermission).toHaveBeenCalledWith(
      52,
      false
    );
    expect(order.slice(0, 2)).toEqual(['updateInbox', 'callbackPermission']);
  });

  it('keeps calling off once turned off, even if refreshing the inbox fails', async () => {
    dispatch.mockRejectedValue(new Error('offline'));
    const wrapper = mountPage();

    await wrapper.findAll('button').at(0).trigger('click');
    await flushPromises();

    expect(alert).toHaveBeenCalledWith('INBOX_MGMT.EDIT.API.SUCCESS_MESSAGE');
    expect(wrapper.find('#call-routing-sequential-52').exists()).toBe(false);
  });

  it('saves the permission message', async () => {
    const wrapper = mountPage();
    await wrapper
      .find('#call-permission-request-52')
      .setValue(' Can we call? ');
    await saveButton(wrapper).trigger('click');
    await flushPromises();

    expect(dispatch).toHaveBeenCalledWith('inboxes/updateInbox', {
      id: 52,
      formData: false,
      channel: {
        provider_config: {
          ...inbox.provider_config,
          call_permission_request_body: 'Can we call?',
          missed_call_message_enabled: false,
          missed_call_message: null,
        },
      },
    });
    expect(InboxesAPI.setCallRouting).not.toHaveBeenCalled();
  });

  it('turns WhatsApp calling off straight away', async () => {
    const wrapper = mountPage();
    await wrapper.findAll('button').at(0).trigger('click');
    await flushPromises();

    expect(InboxesAPI.disableWhatsappCalling).toHaveBeenCalledWith(52);
  });

  it("explains why calling couldn't be turned on when WhatsApp refuses the hours", async () => {
    InboxesAPI.enableWhatsappCalling.mockRejectedValue({
      response: { status: 422, data: { message: 'Invalid timezone_id' } },
    });
    const wrapper = mountPage({ provider_config: { calling_enabled: false } });

    await wrapper.find('input[type="checkbox"]').setValue(true);
    await flushPromises();

    expect(alert).toHaveBeenCalledWith('Invalid timezone_id');
    // DA, 12/12: além do motivo, o pedido de ajuda com o e-mail pronto.
    expect(wrapper.find('[data-meta-recusou]').exists()).toBe(true);
  });

  // DA, 12/12: depois da recusa, a faixa de quem veio do agente leva ao pedido de ajuda, e não a ativar de novo.
  it('after WhatsApp refuses, the agent banner points to the help request', async () => {
    rota.query = { voltar: '/app/accounts/1/agentes/84', nome: 'Bia' };
    InboxesAPI.enableWhatsappCalling.mockRejectedValue({
      response: { status: 422, data: {} },
    });
    const wrapper = mountPage({ provider_config: { calling_enabled: false } });

    await wrapper.find('input[type="checkbox"]').setValue(true);
    await flushPromises();

    expect(wrapper.get('[data-veio-do-agente]').text()).toContain(
      'VEIO_RECUSOU'
    );
  });

  // Codex, 12/12: sem resposta da Meta não é recusa; não oferece o pedido de liberação.
  it('does not blame WhatsApp when the request itself fails', async () => {
    InboxesAPI.enableWhatsappCalling.mockRejectedValue({
      response: { status: 500, data: {} },
    });
    const wrapper = mountPage({ provider_config: { calling_enabled: false } });

    await wrapper.find('input[type="checkbox"]').setValue(true);
    await flushPromises();

    expect(alert).toHaveBeenCalled();
    expect(wrapper.find('[data-meta-recusou]').exists()).toBe(false);
  });

  // #3759 — quem veio da linha "Ligações" de um agente vê de onde veio e volta para lá ao ativar as ligações.
  it('takes whoever came from an agent back to it once calling is on', async () => {
    rota.query = { voltar: '/app/accounts/1/agentes/84', nome: 'Bia' };
    const wrapper = mountPage({ provider_config: { calling_enabled: false } });

    expect(wrapper.find('[data-veio-do-agente]').exists()).toBe(true);
    await wrapper.find('input[type="checkbox"]').setValue(true);
    await flushPromises();

    expect(InboxesAPI.enableWhatsappCalling).toHaveBeenCalledWith(52);
    expect(push).toHaveBeenCalledWith('/app/accounts/1/agentes/84');
  });

  it('takes them back too when "Receber ligações" is saved on again', async () => {
    rota.query = {
      voltar: '/app/accounts/1/agentes/84',
      nome: 'Bia',
      ja_atende: '1',
    };
    const wrapper = mountPage({ inbound_calls_enabled: false });
    await wrapper.find('[data-receber-ligacoes] input').setValue(true);
    expect(push).not.toHaveBeenCalled();

    await saveButton(wrapper).trigger('click');
    await flushPromises();

    expect(InboxesAPI.setInboundCalls).toHaveBeenCalledWith(52, true);
    expect(push).toHaveBeenCalledWith('/app/accounts/1/agentes/84');
    expect(alert).toHaveBeenCalledTimes(1);
    expect(alert).toHaveBeenCalledWith(
      'AGENTS.JORNADA.PAGINA.LIGACOES.CAIXA.PRONTO_DE_NOVO'
    );
  });

  // Codex, 12/12: "Receber ligações" salvou e gravar falhou; a releitura da caixa não pode levar embora o que a pessoa
  // mudou nem dizer que deu certo.
  it('stays on the page when another step of the same save fails', async () => {
    rota.query = { voltar: '/app/accounts/1/agentes/84', nome: 'Bia' };
    InboxesAPI.setCallRecording.mockRejectedValue(new Error('falhou'));
    const wrapper = mountPage({ inbound_calls_enabled: false });
    await wrapper.find('[data-receber-ligacoes] input').setValue(true);
    await wrapper
      .findComponent(CallAfterCall)
      .vm.$emit('update:recordingEnabled', false);

    await saveButton(wrapper).trigger('click');
    await flushPromises();

    expect(push).not.toHaveBeenCalled();
    expect(alert).toHaveBeenCalledWith(
      'AGENTS.JORNADA.PAGINA.LIGACOES.CAIXA.ERRO_AO_SALVAR'
    );

    // DA, 12/12: "Receber ligações" já gravou na primeira tentativa; a segunda, que dá certo, ainda leva de volta.
    InboxesAPI.setCallRecording.mockResolvedValue({});
    await wrapper.setProps({
      inbox: { ...inbox, inbound_calls_enabled: true },
    });
    await wrapper
      .findComponent(CallAfterCall)
      .vm.$emit('update:recordingEnabled', false);
    await saveButton(wrapper).trigger('click');
    await flushPromises();
    expect(push).toHaveBeenCalledWith('/app/accounts/1/agentes/84');
  });

  it('tells whoever came from an agent what is missing on this inbox', async () => {
    rota.query = { voltar: '/app/accounts/1/agentes/84', nome: 'Bia' };
    const faixa = w => w.get('[data-veio-do-agente]').text();
    expect(faixa(mountPage({ inbound_calls_enabled: false }))).toContain(
      'VEIO_PAUSADO'
    );
    expect(faixa(mountPage())).toContain('VEIO_JA_LIGADO');
    expect(
      faixa(mountPage({ provider_config: { calling_enabled: false } }))
    ).toContain('CAIXA.VEIO');
  });

  it('ignores a way back outside this account', () => {
    rota.query = { voltar: 'https://example.com/', nome: 'Bia' };
    const wrapper = mountPage();

    expect(wrapper.find('[data-veio-do-agente]').exists()).toBe(false);
  });

  it('only offers to turn calling on while it is off', () => {
    const wrapper = mountPage({ provider_config: { calling_enabled: false } });

    expect(wrapper.findAll('input[type="checkbox"]')).toHaveLength(1);
    expect(wrapper.findAll('button')).toHaveLength(0);
  });

  // Fork (upgrade 4.20.1, #3120): a WhatsApp call rings as on the fork (Inbox#rings_for_calls? is Twilio only), so the
  // page leaves out who rings, business hours (and their check with WhatsApp) and wrap-up.
  it('leaves who rings, business hours and wrap-up off the page and never checks the call hours', async () => {
    const wrapper = mountPage({ business_hours_calls_enabled: true });
    await flushPromises();

    expect(wrapper.find('#call-routing-sequential-52').exists()).toBe(false);
    expect(wrapper.findComponent(CallBusinessHours).exists()).toBe(false);
    expect(wrapper.findComponent(CallAfterCall).props('showWrapUp')).toBe(
      false
    );
    expect(InboxesAPI.getWhatsappCallHours).not.toHaveBeenCalled();
  });

  it('can save again when refreshing the inbox fails', async () => {
    dispatch.mockRejectedValue(new Error('offline'));
    const wrapper = mountPage();

    await wrapper
      .findComponent(CallAfterCall)
      .vm.$emit('update:recordingEnabled', false);
    await saveButton(wrapper).trigger('click');
    await flushPromises();
    await saveButton(wrapper).trigger('click');
    await flushPromises();

    expect(InboxesAPI.setCallRecording).toHaveBeenCalledTimes(2);
  });

  it('saves the permission message before the call settings, so its whole provider_config does not overwrite them', async () => {
    const wrapper = mountPage();
    await wrapper
      .findComponent(CallAfterCall)
      .vm.$emit('update:recordingEnabled', false);
    await wrapper.find('#call-permission-request-52').setValue('Can we call?');
    await saveButton(wrapper).trigger('click');
    await flushPromises();

    const updateInboxOrder =
      dispatch.mock.invocationCallOrder[
        dispatch.mock.calls.findIndex(
          ([action]) => action === 'inboxes/updateInbox'
        )
      ];
    const [recordingOrder] =
      InboxesAPI.setCallRecording.mock.invocationCallOrder;
    expect(updateInboxOrder).toBeLessThan(recordingOrder);
    expect(InboxesAPI.setCallRouting).not.toHaveBeenCalled();
  });
});
