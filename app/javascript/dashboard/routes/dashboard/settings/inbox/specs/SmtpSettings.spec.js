import { flushPromises, shallowMount } from '@vue/test-utils';
import { createStore } from 'vuex';
import { useAlert } from 'dashboard/composables';
import SmtpSettings from '../SmtpSettings.vue';

vi.mock('dashboard/composables', () => ({
  useAlert: vi.fn(),
}));

const caixa = extra => ({
  id: 1,
  smtp_enabled: true,
  smtp_address: 'smtp.loja.test',
  smtp_port: 587,
  smtp_login: 'contato@loja.test',
  smtp_password: 'senha',
  smtp_domain: 'loja.test',
  ...extra,
});

const montar = ({ inbox = caixa(), updateInboxSMTP = vi.fn() } = {}) =>
  shallowMount(SmtpSettings, {
    props: { inbox },
    global: {
      plugins: [
        createStore({
          getters: { 'inboxes/getUIFlags': () => ({ isUpdatingSMTP: false }) },
          actions: { 'inboxes/updateInboxSMTP': updateInboxSMTP },
        }),
      ],
      mocks: { $t: key => key, $route: { params: { accountId: 7 } } },
      stubs: {
        SettingsFieldSection: { template: '<section><slot /></section>' },
        'woot-input': { template: '<input />' },
        RouterLink: {
          props: ['to'],
          template: '<a :data-para="JSON.stringify(to)"><slot /></a>',
        },
      },
    },
  });

const campoDaSenha = wrapper =>
  wrapper.find('[data-campo-do-aviso="senha_de_envio"]');

// #3715: a senha de envio recusada ao salvar aparece embaixo do campo, e o sucesso diz o próximo passo.
describe('SmtpSettings', () => {
  beforeEach(() => useAlert.mockClear());

  it('marca o campo da senha quando o e-mail recusa a senha', async () => {
    const recusa = Object.assign(new Error('Autenticação SMTP falhou'), {
      codigo: 'saida_senha',
    });
    const wrapper = montar({
      updateInboxSMTP: vi.fn().mockRejectedValue(recusa),
    });

    await wrapper.find('form').trigger('submit');
    await flushPromises();

    const erro = wrapper.find('[data-erro-da-senha]');
    expect(erro.text()).toBe('INBOX_MGMT.SMTP.PASSWORD.RECUSADA');
    expect(erro.attributes('role')).toBe('alert');
    // O pedido ao suporte vem junto, pronto, com o motivo da senha de envio.
    const ajuda = wrapper.findComponent({ name: 'PedirAjudaAEquipe' });
    expect(ajuda.exists()).toBe(true);
    expect(ajuda.props('motivo')).toBe('EMAIL_ENVIO_SENHA');
    expect(campoDaSenha(wrapper).attributes('label')).toBe(
      'INBOX_MGMT.SMTP.PASSWORD.LABEL_ENVIO'
    );
    expect(useAlert).not.toHaveBeenCalled();
  });

  it('com as respostas paradas, o sucesso manda reenviar', async () => {
    const wrapper = montar({
      inbox: caixa({ email_motivo_da_queda: 'envio_recusado' }),
    });

    await wrapper.find('form').trigger('submit');
    await flushPromises();

    expect(useAlert).toHaveBeenCalledWith(
      'INBOX_MGMT.SMTP.EDIT.SUCCESS_ENVIO_CURTO'
    );
    // O aviso some; a linha do próximo passo fica, com o caminho até as conversas da caixa.
    await wrapper.setProps({ inbox: caixa() });
    const linha = wrapper.find('[data-envio-salvo]');
    expect(linha.text()).toBe('INBOX_MGMT.SMTP.EDIT.SUCCESS_ENVIO');
    const link = wrapper.find('[data-ver-conversas]');
    expect(JSON.parse(link.attributes('data-para'))).toEqual({
      name: 'inbox_dashboard',
      params: { accountId: 7, inbox_id: 1 },
    });
  });

  it('outra recusa depois de salvar tira a linha de salvo', async () => {
    const recusa = Object.assign(new Error('Autenticação SMTP falhou'), {
      codigo: 'saida_senha',
    });
    const wrapper = montar({
      inbox: caixa({ email_motivo_da_queda: 'envio_recusado' }),
      updateInboxSMTP: vi
        .fn()
        .mockResolvedValueOnce(true)
        .mockRejectedValueOnce(recusa),
    });

    await wrapper.find('form').trigger('submit');
    await flushPromises();
    expect(wrapper.find('[data-envio-salvo]').exists()).toBe(true);

    await wrapper.find('form').trigger('submit');
    await flushPromises();
    expect(wrapper.find('[data-envio-salvo]').exists()).toBe(false);
    expect(wrapper.find('[data-erro-da-senha]').exists()).toBe(true);
  });

  it('desligar o envio não diz que a senha foi salva', async () => {
    const wrapper = montar({
      inbox: caixa({
        smtp_enabled: false,
        email_motivo_da_queda: 'envio_recusado',
      }),
    });

    await wrapper.find('form').trigger('submit');
    await flushPromises();

    expect(useAlert).toHaveBeenCalledWith(
      'INBOX_MGMT.SMTP.EDIT.SUCCESS_MESSAGE'
    );
    expect(wrapper.find('[data-envio-salvo]').exists()).toBe(false);
  });

  it('sem respostas paradas, salvar não mostra a linha de reenviar', async () => {
    const wrapper = montar();

    await wrapper.find('form').trigger('submit');
    await flushPromises();

    expect(wrapper.find('[data-envio-salvo]').exists()).toBe(false);
  });

  it('outro erro continua no aviso de sempre', async () => {
    const wrapper = montar({
      updateInboxSMTP: vi.fn().mockRejectedValue(new Error('Porta fechada')),
    });

    await wrapper.find('form').trigger('submit');
    await flushPromises();

    expect(useAlert).toHaveBeenCalledWith('Porta fechada');
    expect(wrapper.find('[data-erro-da-senha]').exists()).toBe(false);
  });
});
