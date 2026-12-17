import { defineComponent, ref } from 'vue';
import { config, mount, RouterLinkStub } from '@vue/test-utils';
import { createI18n } from 'vue-i18n';
import { createStore } from 'vuex';
import MessageError from '../MessageError.vue';
import chatlist from 'dashboard/i18n/locale/pt_BR/chatlist.json';
import richMessage from 'dashboard/i18n/locale/pt_BR/richMessage.json';
import erroDaMeta from 'dashboard/i18n/locale/pt_BR/erroDaMeta.json';
import { provideMessageContext } from '../provider.js';
import { MESSAGE_STATUS, ORIENTATION } from '../constants';

const AGORA = Math.floor(Date.now() / 1000);
const DOIS_DIAS = 2 * 24 * 60 * 60;
const MOTIVO =
  'Fora da janela de 24 horas: o cliente não escreve há mais de um dia.';

// Troca o i18n vazio do setup global pelos catálogos de verdade.
const i18n = createI18n({
  legacy: false,
  locale: 'pt_BR',
  messages: { pt_BR: { ...chatlist, ...richMessage, ...erroDaMeta } },
});

// Caixa 5 é WhatsApp (Cloud); caixa 6 é API; caixa 7 é WhatsApp por QR Code (WAHA); caixa 8 é e-mail;
// caixa 9 é WhatsApp (Cloud) que pede reconexão.
const CAIXAS = {
  5: { id: 5, channel_type: 'Channel::Whatsapp', provider: 'whatsapp_cloud' },
  6: { id: 6, channel_type: 'Channel::Api' },
  7: { id: 7, channel_type: 'Channel::Api', waha_provider: true },
  8: { id: 8, channel_type: 'Channel::Email' },
  9: {
    id: 9,
    channel_type: 'Channel::Whatsapp',
    provider: 'whatsapp_cloud',
    reauthorization_required: true,
  },
};
const abreTela = ref(true);
vi.mock('dashboard/components-next/sidebar/fork/usePodeAbrir', () => ({
  usePodeAbrir: () => ({ podeAbrir: () => abreTela.value }),
}));
const usuario = ref({});
const comPermissoes = permissions => {
  usuario.value = { accounts: [{ id: 1, permissions }] };
};
const store = createStore({
  getters: {
    'inboxes/getInboxById': () => id => CAIXAS[id] || {},
    getSelectedChat: () => ({}),
    getCurrentUser: () => usuario.value,
    getCurrentAccountId: () => 1,
  },
});
config.global.plugins = [i18n, store];
config.global.stubs = { RouterLink: RouterLinkStub };

const MOTIVO_SEM_ESPACO = `https://graph.exemplo.com/v21.0/${'a1b2c3d4e5'.repeat(9)}`;

const ERRO_PAGAMENTO = '131042: Business eligibility payment issue';
const ERRO_24_HORAS = '131047: Re-engagement message';

const mountError = (context = {}, error = MOTIVO, readOnly = false) => {
  const onRetry = vi.fn();
  const TestHost = defineComponent({
    components: { MessageError },
    setup() {
      provideMessageContext({
        orientation: ref(ORIENTATION.RIGHT),
        status: ref(MESSAGE_STATUS.FAILED),
        createdAt: ref(AGORA),
        content: ref('Temos estes horários livres.'),
        attachments: ref([]),
        ...context,
      });
      return { onRetry, error, readOnly };
    },
    template:
      '<MessageError :error="error" :read-only="readOnly" @retry="onRetry" />',
  });

  const wrapper = mount(TestHost);

  return { wrapper, onRetry };
};

describe('motivo da falha na conversa', () => {
  beforeEach(() => comPermissoes(['agent']));

  it('escreve o motivo embaixo da mensagem, sem depender de passar o mouse', () => {
    const { wrapper } = mountError();
    const reason = wrapper
      .findAll('span')
      .find(node => node.text() === `Falha ao enviar. ${MOTIVO}`);

    expect(reason.exists()).toBe(true);
    expect(wrapper.html()).not.toContain('group-hover');
    expect(wrapper.html()).not.toContain('invisible');
  });

  it('quebra em qualquer ponto o motivo com trecho longo sem espaço', () => {
    const { wrapper } = mountError({}, MOTIVO_SEM_ESPACO);
    const reason = wrapper
      .findAll('span')
      .find(node => node.text() === `Falha ao enviar. ${MOTIVO_SEM_ESPACO}`);

    expect(reason.classes()).toContain('[overflow-wrap:anywhere]');
    expect(reason.classes()).toContain('min-w-0');
  });

  it('a pontuação do título vem do catálogo do fork', () => {
    const original = i18n.global.getLocaleMessage('pt_BR');
    i18n.global.setLocaleMessage('pt_BR', {
      ...original,
      RICH_MESSAGE: {
        ...original.RICH_MESSAGE,
        FAILURE: { ...original.RICH_MESSAGE.FAILURE, TITLE: '{title} —' },
      },
    });

    const { wrapper } = mountError();
    i18n.global.setLocaleMessage('pt_BR', original);

    expect(wrapper.text()).toContain(`Falha ao enviar — ${MOTIVO}`);
    expect(richMessage.RICH_MESSAGE.FAILURE.TITLE).toBe('{title}.');
  });

  it('tem o botão Enviar de novo com rótulo e alvo de toque de 44 px', async () => {
    const { wrapper, onRetry } = mountError();
    const button = wrapper.get('button');

    expect(button.text()).toBe('Enviar de novo');
    expect(button.classes()).toContain('min-h-11');
    expect(button.attributes('disabled')).toBeUndefined();

    await button.trigger('click');
    expect(onRetry).toHaveBeenCalledTimes(1);
  });

  it('trava o botão enquanto a mensagem não está como falha (reenvio em andamento)', async () => {
    const { wrapper, onRetry } = mountError({
      status: ref(MESSAGE_STATUS.PROGRESS),
    });
    const button = wrapper.get('button');

    expect(button.attributes('disabled')).toBeDefined();
    await button.trigger('click');
    expect(onRetry).not.toHaveBeenCalled();
  });

  it('depois de um dia mostra o motivo, sem o botão', () => {
    const { wrapper } = mountError({ createdAt: ref(AGORA - DOIS_DIAS) });

    expect(wrapper.text()).toContain(MOTIVO);
    expect(wrapper.find('button').exists()).toBe(false);
  });

  // #3464: no WhatsApp por QR Code não há janela de 24 horas; a caixa pode voltar dias depois.
  it('no WhatsApp por QR Code, o botão continua depois de um dia', () => {
    const { wrapper } = mountError({
      createdAt: ref(AGORA - DOIS_DIAS),
      inboxId: ref(7),
    });

    expect(wrapper.get('button').text()).toBe('Enviar de novo');
  });

  // #3715: o e-mail não tem janela; a senha de envio consertada dias depois ainda reenvia.
  it('no e-mail, o botão continua depois de um dia', () => {
    const { wrapper } = mountError({
      createdAt: ref(AGORA - DOIS_DIAS),
      inboxId: ref(8),
    });

    expect(wrapper.get('button').text()).toBe('Enviar de novo');
  });

  it('sem texto e sem anexo mostra o motivo, sem o botão', () => {
    const { wrapper } = mountError({ content: ref(null) });

    expect(wrapper.text()).toContain(MOTIVO);
    expect(wrapper.find('button').exists()).toBe(false);
  });

  it('só com anexo ainda dá para enviar de novo', () => {
    const { wrapper } = mountError({
      content: ref(null),
      attachments: ref([{ id: 1, fileType: 'image' }]),
    });

    expect(wrapper.find('button').exists()).toBe(true);
  });

  it('acompanha o lado da mensagem', () => {
    const right = mountError().wrapper;
    const left = mountError({ orientation: ref(ORIENTATION.LEFT) }).wrapper;

    expect(right.get('div').classes()).toContain('ml-auto');
    expect(left.get('div').classes()).not.toContain('ml-auto');
  });

  describe('erro da Meta em caixa WhatsApp (chat#1655)', () => {
    it('131042 vira frase simples, o que fazer e o detalhe para o suporte', () => {
      const { wrapper } = mountError({ inboxId: ref(5) }, ERRO_PAGAMENTO);

      expect(wrapper.text()).toContain(
        'Não saiu. A conta do WhatsApp está sem forma de pagamento.'
      );
      expect(wrapper.text()).toContain(
        'O que fazer: Quem cuida da conta precisa cadastrar o cartão no Gerenciador do WhatsApp.'
      );
      expect(wrapper.text()).not.toContain('Falha ao enviar');

      const summary = wrapper.get('details summary');
      expect(summary.text()).toBe('Detalhe para o suporte');
      expect(summary.classes()).toContain('min-h-11');
      expect(wrapper.get('details p').text()).toBe(ERRO_PAGAMENTO);
      expect(wrapper.get('button').text()).toBe('Enviar de novo');
    });

    it('131047 esconde o Enviar de novo', () => {
      const { wrapper } = mountError({ inboxId: ref(5) }, ERRO_24_HORAS);

      expect(wrapper.text()).toContain('Agora o WhatsApp só aceita modelo');
      expect(wrapper.find('button').exists()).toBe(false);
    });

    it('131047 em mensagem tocada pelo Híbrido continua traduzido e sem reenvio', () => {
      const { wrapper } = mountError(
        {
          inboxId: ref(5),
          contentAttributes: ref({ whatsappTransportFallback: true }),
        },
        ERRO_24_HORAS
      );

      expect(wrapper.text()).toContain('Não saiu.');
      expect(wrapper.find('button').exists()).toBe(false);
    });

    it('texto sem código (desfecho do Híbrido) fica como hoje', () => {
      const texto = 'O WhatsApp API não confirmou o envio. Confira no celular.';
      const { wrapper } = mountError({ inboxId: ref(5) }, texto);

      expect(wrapper.text()).toContain(`Falha ao enviar. ${texto}`);
      expect(wrapper.find('details').exists()).toBe(false);
      expect(wrapper.find('button').exists()).toBe(true);
    });

    it('caixa que não é WhatsApp mostra o texto cru, como hoje', () => {
      const { wrapper } = mountError({ inboxId: ref(6) }, ERRO_PAGAMENTO);

      expect(wrapper.text()).toContain(`Falha ao enviar. ${ERRO_PAGAMENTO}`);
      expect(wrapper.find('details').exists()).toBe(false);
    });
  });

  describe('canal desconectado da Meta (#3980)', () => {
    const CRU =
      "(#100/33) Unsupported post request. Object with ID '1' does not exist";

    it('quem pode reconectar lê o que houve e tem o botão que leva ao canal, sem o Enviar de novo', () => {
      comPermissoes(['administrator']);
      const { wrapper } = mountError({ inboxId: ref(9) }, CRU);

      expect(wrapper.text()).toContain(
        'Não saiu. O WhatsApp deste canal está desconectado.'
      );
      const link = wrapper.getComponent(RouterLinkStub);
      expect(link.text()).toBe('Reconectar o WhatsApp');
      expect(link.classes()).toContain('min-h-11');
      expect(link.props('to')).toEqual({
        name: 'settings_inbox_show',
        params: { accountId: 1, inboxId: 9 },
      });
      expect(wrapper.find('button').exists()).toBe(false);
    });

    it('quem não pode lê a quem pedir, sem botão que não funciona', () => {
      const { wrapper } = mountError({ inboxId: ref(9) }, CRU);

      expect(wrapper.text()).toContain('Depois, volte aqui e envie de novo.');
      expect(wrapper.findComponent(RouterLinkStub).exists()).toBe(false);
      expect(wrapper.find('button').exists()).toBe(false);
    });

    it('quem pode reconectar mas não abre a tela do canal lê a quem pedir', () => {
      comPermissoes(['integration_manage']);
      abreTela.value = false;
      const { wrapper } = mountError({ inboxId: ref(9) }, CRU);
      abreTela.value = true;

      expect(wrapper.text()).toContain('Peça a quem cuida da conta');
      expect(wrapper.findComponent(RouterLinkStub).exists()).toBe(false);
    });

    it('o texto cru da Meta só existe dentro do detalhe para o suporte, fechado', () => {
      const { wrapper } = mountError({ inboxId: ref(9) }, CRU);

      expect(wrapper.get('details').attributes('open')).toBeUndefined();
      wrapper.get('details').element.remove();
      expect(wrapper.text()).not.toContain('Unsupported');
    });

    it('o canal voltou: o Enviar de novo volta', () => {
      comPermissoes(['administrator']);
      const { wrapper } = mountError({ inboxId: ref(5) }, CRU);

      expect(wrapper.text()).toContain(
        'O WhatsApp deste canal estava desconectado.'
      );
      expect(wrapper.getComponent(RouterLinkStub).text()).toBe('Ver o canal');
      expect(wrapper.get('button').text()).toBe('Enviar de novo');
    });

    it('o canal voltou, mas a mensagem passou de um dia: diz para escrever outra, sem mandar reenviar', () => {
      comPermissoes(['administrator']);
      const { wrapper } = mountError(
        { inboxId: ref(5), createdAt: ref(AGORA - 2 * 24 * 60 * 60) },
        CRU
      );

      expect(wrapper.text()).toContain('Se ainda precisar, escreva outra.');
      expect(wrapper.text()).not.toContain('Enviar de novo');
      expect(wrapper.find('button').exists()).toBe(false);
      expect(wrapper.findComponent(RouterLinkStub).exists()).toBe(false);
    });

    it.each([['administrator'], ['agent']])(
      'canal fora e mensagem de mais de um dia (%s): reconectar e escrever de novo, sem prometer o reenvio',
      papel => {
        comPermissoes([papel]);
        const { wrapper } = mountError(
          { inboxId: ref(9), createdAt: ref(AGORA - 2 * 24 * 60 * 60) },
          CRU
        );

        expect(wrapper.text()).toContain('Depois, escreva a mensagem de novo.');
        expect(wrapper.text()).not.toContain('envie de novo');
      }
    );

    it('quem só lê a conversa vê só o motivo', () => {
      comPermissoes(['administrator']);
      const { wrapper } = mountError({ inboxId: ref(9) }, CRU, true);

      expect(wrapper.text()).toContain('está desconectado.');
      expect(wrapper.text()).not.toContain('O que fazer');
      expect(wrapper.findComponent(RouterLinkStub).exists()).toBe(false);
    });
  });
});
