import { computed, defineComponent, h } from 'vue';
import { mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import Message from '../Message.vue';
import { MESSAGE_STATUS, MESSAGE_TYPES } from '../constants';
import { AGORA, montagem } from './montarMensagem';
import { PELES, fornecerFuso, fornecerPele } from '../../conversa-canal/pele';

// #3571: o lado da linha de ligação na conversa, com a pele do WhatsApp. O que a empresa faz
// fica à direita (como a bolha enviada); o que o cliente faz, à esquerda. O cartão sozinho
// (LigacaoDoWhatsapp.spec) não pega o lado: quem decide é o Message.vue.
withFullI18n('pt_BR');

vi.mock('vue-router', () => ({ useRoute: () => ({ query: {}, params: {} }) }));

const comPele = filho =>
  defineComponent({
    setup() {
      fornecerPele(computed(() => PELES.WHATSAPP));
      fornecerFuso(computed(() => 'America/Sao_Paulo'));
      return () => filho();
    },
  });

const montar = props =>
  mount(
    comPele(() =>
      h(Message, {
        id: 1,
        status: MESSAGE_STATUS.SENT,
        // O servidor grava o texto da ligação; sem texto a mensagem não aparece.
        content: 'Ligação de voz',
        conversationId: 7,
        createdAt: AGORA,
        currentUserId: 1,
        ...props,
      })
    ),
    {
      global: {
        ...montagem,
        // O balão da ligação do Chatwoot (com gravação) lê a loja Pinia; aqui só importa o lado.
        stubs: { ...montagem.stubs, VoiceCallBubble: true },
      },
    }
  );

// Linha de aviso do WAHA (waha_call_summary), como o servidor grava.
const linhaDoWaha = resumo =>
  montar({
    messageType: MESSAGE_TYPES.ACTIVITY,
    contentAttributes: {
      wahaCallSummary: { at: '2026-12-09T13:00:00Z', ...resumo },
    },
  });

const ladoDaLinha = wrapper => {
  const linha = wrapper.find('[data-lado-da-ligacao]');
  expect(wrapper.find('[data-ligacao-do-whatsapp]').exists()).toBe(true);
  return {
    lado: linha.attributes('data-lado-da-ligacao'),
    classes: linha.classes(),
  };
};

const FEITAS = {
  chamando: { outcome: 'ringing' },
  'não atendeu': { outcome: 'missed', motivo: 'nao_atendeu' },
  recusada: { outcome: 'rejected', motivo: 'recusada' },
  'em ligação': { outcome: 'accepted' },
  atendida: { outcome: 'accepted', ended: true, duracao: 95 },
  caiu: { outcome: 'accepted', ended: true, duracao: 40, caiu: true },
};

describe('Message: lado da ligação do WAHA (#3571)', () => {
  it.each(Object.entries(FEITAS))(
    'a ligação feita pelo atendente (%s) fica à direita, como a bolha enviada',
    (_estado, resumo) => {
      const { lado, classes } = ladoDaLinha(
        linhaDoWaha({ direcao: 'saida', agente: 'Marina', ...resumo })
      );

      expect(lado).toBe('right');
      expect(classes).toContain('justify-end');
      expect(classes).not.toContain('justify-start');
    }
  );

  it.each([
    ['perdida', { outcome: 'missed' }],
    ['recusada', { outcome: 'rejected' }],
    [
      'atendida pelo painel',
      { outcome: 'accepted', agente: 'Marina', duracao: 60 },
    ],
    [
      'atendida no celular',
      { outcome: 'accepted', noCelular: true, duracao: 30 },
    ],
  ])(
    'a ligação recebida do cliente (%s) continua à esquerda',
    (_estado, resumo) => {
      const { lado, classes } = ladoDaLinha(linhaDoWaha(resumo));

      expect(lado).toBe('left');
      expect(classes).toContain('justify-start');
      expect(classes).not.toContain('justify-end');
    }
  );

  it('o aviso comum (sem ligação) não ganha lado', () => {
    const wrapper = montar({
      messageType: MESSAGE_TYPES.ACTIVITY,
      content: 'Conversa atribuída a Marina',
      contentAttributes: {},
    });

    expect(wrapper.find('[data-lado-da-ligacao]').exists()).toBe(false);
  });
});

describe('Message: lado da ligação da Cloud API (#3571)', () => {
  const ligacaoDaCloud = ({ messageType, call, sender, attachments = [] }) =>
    montar({
      messageType,
      contentType: 'voice_call',
      call,
      sender,
      attachments,
      contentAttributes: {},
    });

  const ladoDaMensagem = wrapper => wrapper.get('#message1').classes();

  it.each([
    ['atendida', 'completed'],
    ['não atendida', 'no-answer'],
    ['recusada', 'rejected'],
  ])(
    'a feita pela empresa (%s) fica à direita, no cartão do app',
    (_estado, status) => {
      const wrapper = ligacaoDaCloud({
        messageType: MESSAGE_TYPES.OUTGOING,
        call: { status, direction: 'outgoing' },
        sender: { id: 1, name: 'Marina', type: 'User' },
      });

      expect(wrapper.find('[data-ligacao-do-whatsapp]').exists()).toBe(true);
      expect(ladoDaMensagem(wrapper)).toContain('justify-end');
    }
  );

  it('a feita pela empresa com gravação (balão do Chatwoot) também fica à direita', () => {
    const wrapper = ligacaoDaCloud({
      messageType: MESSAGE_TYPES.OUTGOING,
      call: {
        status: 'completed',
        direction: 'outgoing',
        recordingUrl: 'https://x/gravacao.mp3',
      },
      sender: { id: 1, name: 'Marina', type: 'User' },
    });

    expect(wrapper.find('[data-ligacao-do-whatsapp]').exists()).toBe(false);
    expect(wrapper.find('voice-call-bubble-stub').exists()).toBe(true);
    expect(ladoDaMensagem(wrapper)).toContain('justify-end');
  });

  it('a recebida do cliente fica à esquerda', () => {
    const wrapper = ligacaoDaCloud({
      messageType: MESSAGE_TYPES.INCOMING,
      call: { status: 'completed', direction: 'incoming' },
      sender: { id: 9, name: 'Maria', type: 'contact' },
    });

    expect(wrapper.find('[data-ligacao-do-whatsapp]').exists()).toBe(true);
    expect(ladoDaMensagem(wrapper)).toContain('justify-start');
  });
});
