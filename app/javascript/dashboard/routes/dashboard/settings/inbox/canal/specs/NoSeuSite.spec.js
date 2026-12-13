// #3669 — a parte "No seu site" do chat do site: os quatro cartões, a escolha que salva na hora só com os próprios
// campos (sem desfazer o que outra parte salvou) e quem só pode ver, com tudo travado mas o código à mão.
import { reactive } from 'vue';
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

const montar = ({
  permissoes = ['administrator'],
  inbox = CANAL,
  quemMuda = '',
} = {}) => {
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
    props: { inbox, quemMuda },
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

  it('opens on putting the chat on the site, with the rare options folded', async () => {
    const { wrapper } = montar();
    ['codigo', 'aparencia', 'recursos', 'perguntas'].forEach(cartao =>
      expect(wrapper.find(`[data-cartao="${cartao}"]`).exists()).toBe(true)
    );
    expect(wrapper.find('[data-cartao]').attributes('data-cartao')).toBe(
      'codigo'
    );
    // O endereço fica nos ajustes recolhidos; o resumo já mostra o domínio, sem o "https://".
    expect(
      wrapper.find('[data-cartao="codigo"] [data-mais-opcoes]').text()
    ).toContain('lojaexemplo.com.br');
    expect(
      wrapper.find('[data-acoes-do-codigo] [data-mandar-whatsapp]').exists()
    ).toBe(true);
    // Três chaves na frente; o resto em "Mais opções".
    expect(wrapper.findAll('[data-recurso]')).toHaveLength(3);
    // O botão do chat (#3753) mora na aparência, recolhido, com o resumo do que está no canal.
    expect(wrapper.find('[data-onde]').exists()).toBe(false);
    expect(wrapper.find('[data-botao-do-chat]').text()).toContain(
      'Redondo, no canto direito'
    );
    await wrapper
      .find('[data-cartao="recursos"] [data-mais-opcoes]')
      .trigger('click');
    expect(wrapper.findAll('[data-recurso]').length).toBeGreaterThan(3);
    await wrapper
      .find('[data-cartao="codigo"] [data-mais-opcoes]')
      .trigger('click');
    expect(wrapper.find('[data-site]').text()).toContain('lojaexemplo.com.br');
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

    await wrapper
      .find('[data-cartao="recursos"] [data-mais-opcoes]')
      .trigger('click');
    await chaveDo(wrapper, 'pedirEmail').trigger('click');
    await flushPromises();
    expect(dispatch).toHaveBeenLastCalledWith('inboxes/updateInbox', {
      id: 9,
      formData: false,
      enable_email_collect: false,
    });
  });

  it('saves the chat text once when leaving the field', async () => {
    const { wrapper, dispatch } = montar();
    await wrapper.find('[data-mudar-texto-do-chat]').trigger('click');
    await wrapper.find('[data-titulo-do-chat]').setValue('Olá!');
    await wrapper.find('[data-titulo-do-chat]').trigger('blur');
    await wrapper.find('[data-frase]').trigger('blur');
    await flushPromises();

    expect(dispatch).toHaveBeenCalledTimes(1);
    expect(dispatch).toHaveBeenCalledWith('inboxes/updateInbox', {
      id: 9,
      formData: false,
      channel: { welcome_title: 'Olá!', welcome_tagline: 'Estamos aqui.' },
    });
    expect(
      wrapper.find('[data-cartao="aparencia"] [data-desfazer]').exists()
    ).toBe(true);
  });

  it('keeps the chat text pending when it did not save, and sends it again', async () => {
    const { wrapper, dispatch } = montar();
    await wrapper.find('[data-mudar-texto-do-chat]').trigger('click');
    await wrapper.find('[data-titulo-do-chat]').setValue('Olá!');
    dispatch.mockRejectedValueOnce(new Error('offline'));
    await wrapper.find('[data-titulo-do-chat]').trigger('blur');
    await flushPromises();

    const aparencia = wrapper.findComponent({ name: 'CartaoDaAparencia' });
    expect(aparencia.vm.pendente).toBe(true);
    expect(
      wrapper.find('[data-cartao="aparencia"] [data-erro-de-salvar]').exists()
    ).toBe(true);
    await wrapper.find('[data-titulo-do-chat]').trigger('blur');
    await flushPromises();
    expect(dispatch).toHaveBeenCalledTimes(2);
  });

  it('on a failed save, WhatsApp steps back and the error says what really failed', async () => {
    const { wrapper, dispatch } = montar();
    const whatsapp = () => wrapper.find('[data-mandar-whatsapp]');
    expect(whatsapp().classes()).toContain('bg-n-brand');

    dispatch.mockRejectedValueOnce(new Error('offline'));
    await chaveDo(wrapper, 'emoji_picker').trigger('click');
    await flushPromises();
    const recursos = () => wrapper.find('[data-cartao="recursos"]');
    expect(recursos().text()).toContain('Não deu para ligar');
    expect(recursos().text()).toContain('Tentar ligar de novo');
    expect(whatsapp().classes()).not.toContain('bg-n-brand');

    // Tentou de novo e ligou; o Desfazer que falha é um desligar que não saiu.
    await recursos().find('[data-tentar-de-novo]').trigger('click');
    await flushPromises();
    await wrapper.setProps({
      inbox: {
        ...CANAL,
        selected_feature_flags: [
          ...CANAL.selected_feature_flags,
          'emoji_picker',
        ],
      },
    });
    expect(whatsapp().classes()).toContain('bg-n-brand');
    dispatch.mockRejectedValueOnce(new Error('offline'));
    await recursos().find('[data-desfazer]').trigger('click');
    await flushPromises();
    expect(recursos().text()).toContain('Não deu para desligar');
    expect(recursos().text()).toContain('Tentar desligar de novo');
  });

  it('keeps the code settings open while the site address did not save, and Cancel clears it', async () => {
    const { wrapper, dispatch } = montar();
    const ajustes = () =>
      wrapper.find('[data-cartao="codigo"] [data-ajustes-do-codigo]');
    const alternar = () =>
      wrapper.findAll('[data-cartao="codigo"] [data-mais-opcoes]').at(-1);
    await alternar().trigger('click');
    await wrapper.find('[data-trocar-site]').trigger('click');
    await wrapper
      .find('[data-trocando-site] input')
      .setValue('lojanova.com.br');
    dispatch.mockRejectedValueOnce(new Error('offline'));
    await wrapper.find('[data-trocando-site]').trigger('submit');
    await flushPromises();

    expect(ajustes().find('[data-erro-de-salvar]').exists()).toBe(true);
    expect(alternar().attributes('aria-disabled')).toBe('true');
    await alternar().trigger('click');
    expect(ajustes().exists()).toBe(true);

    // Com o erro, um botão só; e ele manda o endereço que está no campo agora.
    expect(
      wrapper.findAll('[data-trocando-site] button[type="submit"]').length
    ).toBe(0);
    await wrapper
      .find('[data-trocando-site] input')
      .setValue('lojacerta.com.br');
    dispatch.mockRejectedValueOnce(new Error('offline'));
    await ajustes().find('[data-tentar-de-novo]').trigger('click');
    await flushPromises();
    expect(dispatch).toHaveBeenLastCalledWith(
      'inboxes/updateInbox',
      expect.objectContaining({
        channel: expect.objectContaining({ website_url: 'lojacerta.com.br' }),
      })
    );

    await wrapper
      .findAll('[data-trocando-site] button')
      .find(botao => botao.attributes('type') === 'button')
      .trigger('click');
    expect(ajustes().find('[data-erro-de-salvar]').exists()).toBe(false);
    await alternar().trigger('click');
    expect(ajustes().exists()).toBe(false);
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
    expect(wrapper.find('[data-mandar-whatsapp]').exists()).toBe(true);
    // As cores aparecem esmaecidas e sem toque, com a escolhida ainda marcada.
    expect(wrapper.find('[data-cores]').classes()).toContain('opacity-60');
    await wrapper.find('[data-cor="#1F93FF"]').trigger('click');
    expect(dispatch).not.toHaveBeenCalled();
  });

  // O padrão do servidor: perguntas desligadas e em inglês, mensagem em inglês. O site mostra só a mensagem.
  const SO_A_MENSAGEM_EM_INGLES = {
    ...CANAL,
    pre_chat_form_enabled: true,
    pre_chat_form_options: {
      pre_chat_message: 'Share your queries or comments here.',
      pre_chat_fields: [
        {
          name: 'emailAddress',
          label: 'Email Id',
          placeholder: 'Please enter your email address',
          type: 'email',
          field_type: 'standard',
          required: true,
          enabled: false,
        },
      ],
    },
  };

  it('with no question on, says the customer only writes the message and warns only about it', async () => {
    const { wrapper } = montar({
      permissoes: [],
      inbox: SO_A_MENSAGEM_EM_INGLES,
    });
    const resumo = wrapper.find('[data-resumo-das-perguntas]').text();
    expect(resumo).toContain('só a mensagem dele');
    expect(resumo).not.toContain('nenhuma pergunta');
    const aviso = wrapper.find('[data-site-em-ingles]').text();
    expect(aviso).toContain('a mensagem antes de conversar aparece em inglês');
    expect(aviso).not.toContain('perguntas');
  });

  it('for whoever can change, the English notice also talks only about the message', async () => {
    const { wrapper } = montar({ inbox: SO_A_MENSAGEM_EM_INGLES });
    // A prévia recebe as perguntas pelo v-model do cartão: espera a tela assentar.
    await flushPromises();
    const aviso = wrapper.find('[data-traduzimos]').text();
    expect(aviso).toContain(
      'a mensagem antes de conversar ainda está em inglês'
    );
    // O aviso já mostra como fica, e a prévia mostra o que o site mostra hoje (em inglês), sem contradizer o aviso.
    expect(aviso).toContain('Antes de começar, conte um pouco sobre você.');
    const previa = wrapper.find('[data-previa-do-chat]').text();
    expect(previa).toContain('Share your queries or comments here.');
    expect(previa).not.toContain('Antes de começar');
  });

  it('tells who can only view whom to ask, by name', async () => {
    const { wrapper } = montar({
      permissoes: [],
      inbox: SO_A_MENSAGEM_EM_INGLES,
      quemMuda: 'Bruno Lima',
    });
    expect(wrapper.find('[data-site-em-ingles]').text()).toContain(
      'Peça a Bruno Lima para deixar em português'
    );
  });

  it('a question turned off in English is not a notice: the site does not show it', async () => {
    const { wrapper } = montar({
      permissoes: [],
      inbox: {
        ...SO_A_MENSAGEM_EM_INGLES,
        pre_chat_form_options: {
          ...SO_A_MENSAGEM_EM_INGLES.pre_chat_form_options,
          pre_chat_message: 'Fale com a gente',
        },
      },
    });
    expect(wrapper.find('[data-site-em-ingles]').exists()).toBe(false);
  });

  it('for whoever can change, a question turned off in English does not ask to switch to Portuguese', async () => {
    const { wrapper } = montar({
      inbox: {
        ...SO_A_MENSAGEM_EM_INGLES,
        pre_chat_form_options: {
          ...SO_A_MENSAGEM_EM_INGLES.pre_chat_form_options,
          pre_chat_message: 'Fale com a gente',
        },
      },
    });
    expect(wrapper.find('[data-traduzimos]').exists()).toBe(false);
  });

  describe('the chat button on the site (#3753)', () => {
    const abrirBotao = wrapper =>
      wrapper.find('[data-botao-do-chat] [data-mais-opcoes]').trigger('click');
    // O canal acompanha o que salvou, como a loja faz depois do updateInbox.
    const montarVivo = () => {
      const inbox = reactive({ ...CANAL });
      const montado = montar({ inbox });
      montado.dispatch.mockImplementation(async (_acao, { channel }) => {
        Object.assign(inbox, channel || {});
      });
      return montado;
    };
    const pedido = channel => ({ id: 9, formData: false, channel });

    it('saves the corner and the style right away, with Undo, and the code goes without the button', async () => {
      const { wrapper, dispatch } = montarVivo();
      await abrirBotao(wrapper);
      await wrapper.find('[data-onde] [data-opcao="left"] input').setValue();
      await flushPromises();

      expect(dispatch).toHaveBeenLastCalledWith(
        'inboxes/updateInbox',
        pedido({
          bubble_position: 'left',
          bubble_type: 'standard',
          launcher_title: '',
        })
      );
      const botao = wrapper.find('[data-botao-do-chat]');
      expect(botao.text()).toContain(
        'Quem abrir seu site agora já vê o botão assim'
      );
      expect(wrapper.find('[data-botao-da-previa]').classes()).toContain(
        'justify-start'
      );

      await botao.find('[data-desfazer]').trigger('click');
      await flushPromises();
      expect(dispatch).toHaveBeenLastCalledWith(
        'inboxes/updateInbox',
        pedido({
          bubble_position: 'right',
          bubble_type: 'standard',
          launcher_title: '',
        })
      );
      expect(wrapper.find('[data-botao-da-previa]').classes()).toContain(
        'justify-end'
      );

      await wrapper
        .find('[data-jeito] [data-opcao="expanded_bubble"] input')
        .setValue();
      await wrapper.find('[data-texto-do-botao]').setValue('  Fale conosco ');
      await wrapper.find('[data-texto-do-botao]').trigger('blur');
      await flushPromises();
      expect(dispatch).toHaveBeenLastCalledWith(
        'inboxes/updateInbox',
        pedido({
          bubble_position: 'right',
          bubble_type: 'expanded_bubble',
          launcher_title: 'Fale conosco',
        })
      );
      expect(wrapper.find('[data-previa-do-chat]').text()).toContain(
        'Fale conosco'
      );
      // O código a colar não leva mais o botão escrito nele.
      await wrapper.find('[data-copiar-codigo]').trigger('click');
      expect(wrapper.find('[data-cartao="codigo"]').html()).not.toContain(
        'chatwootSettings'
      );
    });

    it('keeps the choice that did not save on screen, warns in the preview and tries again', async () => {
      const { wrapper, dispatch } = montar();
      dispatch.mockRejectedValueOnce(new Error('rede'));
      await abrirBotao(wrapper);
      await wrapper.find('[data-onde] [data-opcao="left"] input').setValue();
      await flushPromises();

      const botao = wrapper.find('[data-botao-do-chat]');
      expect(botao.find('[data-erro-de-salvar]').text()).toContain(
        'Botão do chat no site'
      );
      expect(wrapper.find('[data-botao-nao-salvo]').exists()).toBe(true);
      // Com o erro à vista, o bloco não se recolhe.
      expect(botao.find('[data-mais-opcoes]').attributes('aria-disabled')).toBe(
        'true'
      );

      await botao.find('[data-tentar-de-novo]').trigger('click');
      await flushPromises();
      expect(dispatch).toHaveBeenLastCalledWith(
        'inboxes/updateInbox',
        pedido({
          bubble_position: 'left',
          bubble_type: 'standard',
          launcher_title: '',
        })
      );
      expect(wrapper.find('[data-botao-nao-salvo]').exists()).toBe(false);
    });

    it('does not lose a choice that failed when the next one saves, and undoes to what the server confirmed', async () => {
      const { wrapper, dispatch } = montarVivo();
      dispatch.mockRejectedValueOnce(new Error('rede'));
      await abrirBotao(wrapper);
      await wrapper.find('[data-onde] [data-opcao="left"] input').setValue();
      await flushPromises();
      await wrapper
        .find('[data-jeito] [data-opcao="expanded_bubble"] input')
        .setValue();
      await flushPromises();
      // O segundo pedido leva o canto que falhou: o site fica igual à tela.
      expect(dispatch).toHaveBeenLastCalledWith(
        'inboxes/updateInbox',
        pedido({
          bubble_position: 'left',
          bubble_type: 'expanded_bubble',
          launcher_title: '',
        })
      );

      await wrapper
        .find('[data-botao-do-chat] [data-desfazer]')
        .trigger('click');
      await flushPromises();
      expect(dispatch).toHaveBeenLastCalledWith(
        'inboxes/updateInbox',
        pedido({
          bubble_position: 'right',
          bubble_type: 'standard',
          launcher_title: '',
        })
      );
    });

    it('offers once the choice this browser kept, and forgets it after the answer', async () => {
      localStorage.setItem(
        'widgetBubble_9',
        JSON.stringify({
          position: 'left',
          type: 'expanded_bubble',
          launcherTitle: 'Fale conosco',
        })
      );
      const { wrapper, dispatch } = montar();
      dispatch
        .mockRejectedValueOnce(new Error('rede'))
        .mockRejectedValueOnce(new Error('rede'));
      const aviso = wrapper.find('[data-botao-do-navegador]');
      expect(aviso.text()).toContain(
        'com o texto “Fale conosco”, no canto esquerdo'
      );
      const osTres = {
        id: 9,
        formData: false,
        channel: {
          bubble_position: 'left',
          bubble_type: 'expanded_bubble',
          launcher_title: 'Fale conosco',
        },
      };

      // Não salvou: o "Tentar de novo" repete os três, não só o texto.
      await aviso.find('[data-usar-do-navegador]').trigger('click');
      await flushPromises();
      expect(localStorage.getItem('widgetBubble_9')).not.toBeNull();
      await wrapper.find('[data-tentar-de-novo]').trigger('click');
      await flushPromises();
      expect(localStorage.getItem('widgetBubble_9')).not.toBeNull();
      await wrapper.find('[data-tentar-de-novo]').trigger('click');
      await flushPromises();
      expect(dispatch).toHaveBeenLastCalledWith('inboxes/updateInbox', osTres);
      expect(localStorage.getItem('widgetBubble_9')).toBeNull();
      expect(wrapper.find('[data-botao-do-navegador]').exists()).toBe(false);
      // O bloco aberto pelo aviso continua aberto: o "Salvo · Desfazer" não some junto.
      expect(
        wrapper.find('[data-botao-do-chat] [data-desfazer]').exists()
      ).toBe(true);
    });

    it('forgets in silence a browser choice equal to the channel, and asks nothing of who only sees', async () => {
      localStorage.setItem(
        'widgetBubble_9',
        JSON.stringify({
          position: 'right',
          type: 'standard',
          launcherTitle: 'x',
        })
      );
      const { wrapper } = montar();
      expect(wrapper.find('[data-botao-do-navegador]').exists()).toBe(false);
      expect(localStorage.getItem('widgetBubble_9')).toBeNull();
      wrapper.unmount();

      localStorage.setItem(
        'widgetBubble_9',
        JSON.stringify({ position: 'left', type: 'standard' })
      );
      const soVer = montar({ permissoes: ['agent'] }).wrapper;
      expect(soVer.find('[data-botao-do-navegador]').exists()).toBe(false);
    });

    it('explains a site whose code has the button written in it, and sends the code again', async () => {
      const abrir = vi.spyOn(window, 'open').mockImplementation(() => null);
      const { wrapper } = montar();
      await abrirBotao(wrapper);
      // Antes de salvar, a tela não planta a dúvida.
      expect(wrapper.find('[data-nao-mudou]').exists()).toBe(false);
      await wrapper.find('[data-onde] [data-opcao="left"] input').setValue();
      await flushPromises();
      await wrapper.find('[data-nao-mudou-no-site]').trigger('click');
      expect(wrapper.find('[data-nao-mudou]').text()).toContain(
        'Mande o código novo uma vez'
      );
      await wrapper.find('[data-mandar-de-novo]').trigger('click');
      await flushPromises();
      expect(abrir).toHaveBeenCalledWith(
        expect.stringContaining('https://wa.me/?text='),
        '_blank',
        'noopener,noreferrer'
      );
      expect(wrapper.find('[data-abriu]').exists()).toBe(true);
      abrir.mockRestore();
    });
  });
});
