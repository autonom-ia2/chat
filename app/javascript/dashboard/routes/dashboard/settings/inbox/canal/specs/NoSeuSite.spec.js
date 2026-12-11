// #3669 — a parte "No seu site" do chat do site: os quatro cartões, a escolha que salva na hora só com os próprios
// campos (sem desfazer o que outra parte salvou) e quem só pode ver, com tudo travado mas o código à mão.
import { mount, flushPromises } from '@vue/test-utils';
import { createStore } from 'vuex';
import { withFullI18n } from 'test-i18n';
import NoSeuSite from '../NoSeuSite.vue';

withFullI18n('pt_BR');
Element.prototype.scrollIntoView = () => {};

const CANAL = {
  id: 9,
  name: 'Chat da Loja Exemplo',
  channel_type: 'Channel::WebWidget',
  website_url: 'https://lojaexemplo.com.br',
  web_widget_script:
    '\n    <script>\n      (function(d,t) {\n      })(document,"script");\n    </script>\n  ',
  widget_color: '#1F93FF',
  welcome_title: 'Oi!',
  welcome_tagline: 'Estamos aqui.',
  reply_time: 'in_a_few_minutes',
  // allow_mobile_webview é de Mais ajustes: este cartão não pode desligar.
  selected_feature_flags: ['attachments', 'allow_mobile_webview'],
  enable_email_collect: true,
  allow_messages_after_resolved: true,
  continuity_via_email: false,
  pre_chat_form_enabled: false,
  pre_chat_form_options: { pre_chat_message: '', pre_chat_fields: [] },
};

const montar = ({ permissoes = ['administrator'] } = {}) => {
  const dispatch = vi.fn().mockResolvedValue();
  const store = createStore({
    getters: {
      getCurrentAccountId: () => 1,
      getCurrentUser: () => ({
        id: 1,
        accounts: [{ id: 1, permissions: permissoes }],
      }),
      'accounts/isFeatureEnabledonAccount': () => () => false,
      'accounts/getAccount': () => () => ({ id: 1, name: 'Loja Exemplo' }),
      'globalConfig/isOnChatwootCloud': () => false,
      'attributes/getAttributes': () => [],
    },
  });
  store.dispatch = dispatch;
  const wrapper = mount(NoSeuSite, {
    props: { inbox: CANAL },
    attachTo: document.body,
    global: {
      plugins: [store],
      stubs: {
        'router-link': { template: '<a><slot /></a>' },
        ColorPicker: { template: '<div data-color-picker />' },
      },
    },
  });
  return { wrapper, dispatch };
};

const chaveDo = (wrapper, recurso) =>
  wrapper.find(`[data-recurso="${recurso}"] [role="switch"]`);

describe('NoSeuSite', () => {
  afterEach(() => {
    document.body.innerHTML = '';
    localStorage.clear();
  });

  it('shows the four cards with the site and the code in one line', () => {
    const { wrapper } = montar();
    ['codigo', 'aparencia', 'recursos', 'perguntas'].forEach(cartao =>
      expect(wrapper.find(`[data-cartao="${cartao}"]`).exists()).toBe(true)
    );
    expect(wrapper.find('[data-site]').text()).toContain('lojaexemplo.com.br');
    expect(wrapper.find('[data-codigo-numa-linha]').text()).toContain(
      'Código do chat · Loja Exemplo'
    );
  });

  it('saves a switch right away, sending only its own fields and keeping the other part flag', async () => {
    const { wrapper, dispatch } = montar();
    await chaveDo(wrapper, 'emoji_picker').trigger('click');
    await flushPromises();

    expect(dispatch).toHaveBeenCalledWith('inboxes/updateInbox', {
      id: 9,
      formData: false,
      channel: {
        selected_feature_flags: [
          'allow_mobile_webview',
          'attachments',
          'emoji_picker',
        ],
      },
    });
    expect(wrapper.find('[data-cartao="recursos"]').text()).toContain('Salvo');

    await chaveDo(wrapper, 'pedirEmail').trigger('click');
    await flushPromises();
    expect(dispatch).toHaveBeenLastCalledWith('inboxes/updateInbox', {
      id: 9,
      formData: false,
      enable_email_collect: false,
    });
  });

  it('locks every control for who can only view, and still lets them copy the code', async () => {
    const { wrapper, dispatch } = montar({ permissoes: [] });
    const chaves = wrapper.findAll('[role="switch"]');
    expect(chaves.length).toBeGreaterThan(0);
    chaves.forEach(chave =>
      expect(chave.attributes('aria-disabled')).toBe('true')
    );
    await chaveDo(wrapper, 'emoji_picker').trigger('click');
    await flushPromises();
    expect(dispatch).not.toHaveBeenCalled();
    expect(wrapper.find('[data-trocar-site]').exists()).toBe(false);
    expect(wrapper.find('[data-copiar-codigo]').exists()).toBe(true);
    expect(wrapper.find('[data-abrir-mandar]').exists()).toBe(true);
  });
});
