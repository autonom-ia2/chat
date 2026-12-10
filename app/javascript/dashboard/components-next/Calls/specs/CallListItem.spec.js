// #3509 — a ligação feita pela caixa WAHA mostra por que não houve conversa, no celular e no computador,
// tenha ou não quem ligou (a ligação que falhou mostra o resultado, e o motivo vem ao lado dele).
import { mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import ptBR from 'dashboard/i18n/locale/pt_BR/ligacaoNoPainel.json';
import CallListItem from '../CallListItem.vue';

vi.mock('vue-router', () => ({
  useRoute: () => ({ params: { accountId: '1' } }),
}));

withFullI18n('pt_BR');

const CONVERSA = ptBR.LIGACAO_NO_PAINEL.CONVERSA;
const aoLado = motivo => CONVERSA.MOTIVO_AO_LADO.replace('{motivo}', motivo);

const montar = call =>
  mount(CallListItem, {
    props: {
      call: {
        id: 9,
        provider: 'waha',
        direction: 'outbound',
        status: 'no-answer',
        endReason: 'busy',
        createdAt: Math.floor(Date.now() / 1000),
        contact: { name: 'Carlos Pereira' },
        inbox: { name: 'Vendas', channelType: 'Channel::Api' },
        conversation: { displayId: 42 },
        agent: { name: 'Marina Alves' },
        ...call,
      },
    },
    global: {
      stubs: {
        Avatar: true,
        Icon: true,
        AudioPlayer: true,
        CallStatusBadge: true,
      },
      directives: { tooltip: () => {} },
    },
  });

// Quantas vezes o texto aparece: uma no bloco do celular e uma no do computador.
const vezes = (wrapper, texto) =>
  wrapper.findAll('span').filter(span => span.text() === texto).length;

describe('CallListItem: o motivo da ligação feita (#3509)', () => {
  it('com quem ligou: o motivo ao lado do nome, no celular e no computador', () => {
    const wrapper = montar();

    expect(vezes(wrapper, aoLado(CONVERSA.MOTIVO_OCUPADO))).toBe(2);
  });

  it('sem quem ligou: o motivo ao lado do resultado, no celular e no computador', () => {
    const wrapper = montar({ agent: null, endReason: 'ringing_timeout' });

    expect(vezes(wrapper, aoLado(CONVERSA.MOTIVO_NAO_ATENDEU))).toBe(2);
  });

  it.each(['agent_disconnected', 'session_stopped', 'media_failed'])(
    'falhou (%s): o resultado e "a ligação caiu" ao lado, nunca "não atendeu"',
    motivo => {
      const wrapper = montar({ status: 'failed', endReason: motivo });

      expect(vezes(wrapper, aoLado(CONVERSA.MOTIVO_CAIU))).toBe(2);
      expect(wrapper.text()).not.toContain(CONVERSA.MOTIVO_NAO_ATENDEU);
    }
  );

  it('Twilio e recebidas: sem motivo', () => {
    expect(
      vezes(montar({ provider: 'twilio' }), aoLado(CONVERSA.MOTIVO_OCUPADO))
    ).toBe(0);
    expect(
      vezes(montar({ direction: 'inbound' }), aoLado(CONVERSA.MOTIVO_OCUPADO))
    ).toBe(0);
  });
});

// #3606 — a ligação da agente de IA na lista: ela sozinha leva o nome e o selo; a que ela passou para uma pessoa leva a
// pessoa e "Passada pela IA" (as duas entram no filtro "Atendidas pela agente de IA").
describe('CallListItem: a ligação da agente de IA (#3606)', () => {
  const PAGINA = ptBR.LIGACAO_NO_PAINEL.PAGINA;
  const recebida = {
    direction: 'inbound',
    status: 'completed',
    endReason: null,
  };

  it('atendida só pela IA: o nome dela e o selo', () => {
    const wrapper = montar({
      ...recebida,
      agent: null,
      agenteIa: { id: 7, name: 'Bia' },
    });

    expect(wrapper.text()).toContain('Bia');
    expect(wrapper.findAll('[data-selo-agente-ia]').map(s => s.text())).toEqual(
      [CONVERSA.SELO_IA, CONVERSA.SELO_IA]
    );
  });

  it('passada pela IA para uma pessoa: a pessoa, com "Passada pela IA"', () => {
    const wrapper = montar({ ...recebida, agenteIa: { id: 7, name: 'Bia' } });

    expect(wrapper.text()).toContain('Marina Alves');
    expect(wrapper.findAll('[data-selo-agente-ia]').map(s => s.text())).toEqual(
      [PAGINA.SELO_PASSADA_PELA_IA, PAGINA.SELO_PASSADA_PELA_IA]
    );
  });

  it('atendida só por pessoa: sem selo', () => {
    const wrapper = montar(recebida);

    expect(wrapper.find('[data-selo-agente-ia]').exists()).toBe(false);
  });
});
