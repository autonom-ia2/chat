// #3509 — a linha da ligação feita na conversa diz o mesmo que o cartão: o áudio que não subiu ou a sessão que parou
// antes de o cliente atender é "a ligação caiu", nunca "o cliente não atendeu".
import { computed, ref } from 'vue';
import { mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import ptBR from 'dashboard/i18n/locale/pt_BR/ligacaoNoPainel.json';
import LigacaoDoWhatsapp from '../LigacaoDoWhatsapp.vue';

const resumo = ref({});
vi.mock('../../../message/provider.js', () => ({
  useMessageContext: () => ({
    contentAttributes: computed(() => ({ wahaCallSummary: resumo.value })),
    createdAt: ref(1_700_000_000),
    call: ref(null),
    messageType: ref(2),
    conversationId: ref(42),
  }),
}));
vi.mock('../../useHoraDaPele', () => ({ useHoraDaPele: () => ref('10:30') }));

withFullI18n('pt_BR');

const CONVERSA = ptBR.LIGACAO_NO_PAINEL.CONVERSA;

const detalhe = linha => {
  resumo.value = linha;
  return mount(LigacaoDoWhatsapp, {
    global: { stubs: { GravacaoDaLigacao: true } },
  })
    .find('[data-detalhe-da-ligacao]')
    .text();
};

describe('LigacaoDoWhatsapp: o motivo da ligação feita (#3509)', () => {
  it('a ligação feita que caiu antes de o cliente atender diz "a ligação caiu"', () => {
    expect(
      detalhe({
        outcome: 'missed',
        direcao: 'saida',
        agente: 'Marina',
        motivo: 'caiu',
      })
    ).toBe(CONVERSA.MOTIVO_CAIU);
  });

  it('o cliente que não atendeu continua "o cliente não atendeu"', () => {
    expect(
      detalhe({
        outcome: 'missed',
        direcao: 'saida',
        agente: 'Marina',
        motivo: 'nao_atendeu',
      })
    ).toBe(CONVERSA.MOTIVO_NAO_ATENDEU);
  });
});
