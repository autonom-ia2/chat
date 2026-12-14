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
const { DETALHE } = CONVERSA;

const montar = linha => {
  resumo.value = linha;
  return mount(LigacaoDoWhatsapp, {
    global: { stubs: { GravacaoDaLigacao: true } },
  });
};
const detalhe = linha => {
  const node = montar(linha).find('[data-detalhe-da-ligacao]');
  return node.exists() ? node.text() : '';
};
const titulo = linha => montar(linha).find('[data-titulo-da-ligacao]').text();
const FEITA = { direcao: 'saida', agente: 'Marina' };

describe('LigacaoDoWhatsapp: o motivo da ligação feita (#3509)', () => {
  it('a ligação feita que caiu antes de o cliente atender diz "a ligação caiu"', () => {
    expect(
      detalhe({
        outcome: 'missed',
        direcao: 'saida',
        agente: 'Marina',
        motivo: 'caiu',
      })
    ).toBe(DETALHE.CAIU);
  });

  it('o cliente que não atendeu continua "o cliente não atendeu"', () => {
    expect(
      detalhe({
        outcome: 'missed',
        direcao: 'saida',
        agente: 'Marina',
        motivo: 'nao_atendeu',
      })
    ).toBe(DETALHE.NAO_ATENDEU);
  });
});

describe('LigacaoDoWhatsapp: o cartão da ligação feita (#3571)', () => {
  it('o título diz quem ligou numa frase curta', () => {
    expect(titulo({ ...FEITA, outcome: 'accepted', duracao: 95 })).toBe(
      'Marina ligou'
    );
  });

  it('ainda tocando, diz "Chamando…" e não parece encerrada', () => {
    expect(detalhe({ ...FEITA, outcome: 'ringing' })).toBe(DETALHE.CHAMANDO);
  });

  it.each([
    ['recusou', 'rejected', 'recusada', DETALHE.RECUSADA],
    ['estava em outra ligação', 'missed', 'ocupado', DETALHE.OCUPADO],
    ['não chegou', 'missed', 'nao_chegou', DETALHE.NAO_CHEGOU],
    ['cancelada', 'missed', 'cancelada', DETALHE.CANCELADA],
  ])(
    'o motivo (%s) abre a linha com maiúscula',
    (_m, outcome, motivo, texto) => {
      const linha = detalhe({ ...FEITA, outcome, motivo });
      expect(linha).toBe(texto);
      expect(linha[0]).toBe(linha[0].toLocaleUpperCase('pt-BR'));
    }
  );

  it('atendida e ainda falando: "Em ligação agora", nunca "encerrada"', () => {
    expect(detalhe({ ...FEITA, outcome: 'accepted' })).toBe(
      DETALHE.EM_ANDAMENTO
    );
  });

  it('encerrada mostra a duração; a que caiu, "Caiu depois de…"', () => {
    expect(
      detalhe({ ...FEITA, outcome: 'accepted', ended: true, duracao: 192 })
    ).toBe('3 min 12 s');
    expect(
      detalhe({
        ...FEITA,
        outcome: 'accepted',
        ended: true,
        duracao: 65,
        caiu: true,
      })
    ).toBe('Caiu depois de 1 min 05 s');
    expect(detalhe({ ...FEITA, outcome: 'accepted', ended: true })).toBe(
      DETALHE.ENCERRADA
    );
  });

  it('sem motivo nem duração, a linha de baixo nunca fica vazia', () => {
    expect(detalhe({ ...FEITA, outcome: 'missed' })).toBe(DETALHE.ENCERRADA);
  });
});
