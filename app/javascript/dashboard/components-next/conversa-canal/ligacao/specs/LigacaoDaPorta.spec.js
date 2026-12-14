// #3759 — a ligação da API oficial que a agente de IA atendeu pela porta: o cartão diz quem atendeu, traz o selo e
// "Tudo o que foi dito" com o resumo, como a da WAHA. Sem a agente, a ligação da API oficial fica como era.
import { computed, ref } from 'vue';
import { mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import ptBR from 'dashboard/i18n/locale/pt_BR/ligacaoNoPainel.json';
import canal from 'dashboard/i18n/locale/pt_BR/conversaCanal.json';
import LigacaoDoWhatsapp from '../LigacaoDoWhatsapp.vue';
import FalasAoVivo from '../FalasAoVivo.vue';
import GravacaoDaLigacao from '../GravacaoDaLigacao.vue';
import { ligacaoDaCloudNoCartao, resumoDaLigacaoDaCloud } from '../ligacao';

const chamada = ref(null);
vi.mock('../../../message/provider.js', () => ({
  useMessageContext: () => ({
    contentAttributes: computed(() => ({})),
    createdAt: ref(1_700_000_000),
    call: chamada,
    messageType: ref(0),
    conversationId: ref(42),
  }),
}));
vi.mock('../../useHoraDaPele', () => ({ useHoraDaPele: () => ref('09:10') }));

withFullI18n('pt_BR');

const CONVERSA = ptBR.LIGACAO_NO_PAINEL.CONVERSA;
const FALAS = [
  { lado: 'agente', texto: 'Oi! Aqui é a Bia.', t: 1 },
  { lado: 'cliente', texto: 'Quero um seguro viagem', t: 3 },
];
const DA_AGENTE = {
  id: 7,
  status: 'completed',
  direction: 'incoming',
  providerCallId: 'wacid.123',
  durationSeconds: 95,
  agenteIaNome: 'Bia',
  falasAoVivo: FALAS,
  resumo: { estado: 'pronto', quis: 'Seguro viagem', combinado: 'Proposta' },
};

const montar = ligacao => {
  chamada.value = ligacao;
  return mount(LigacaoDoWhatsapp, {
    global: { stubs: { GravacaoDaLigacao: true, FalasAoVivo: true } },
  });
};

describe('LigacaoDoWhatsapp: a ligação da porta oficial (#3759)', () => {
  it('diz quem atendeu, com o selo da agente de IA', () => {
    const cartao = montar(DA_AGENTE);

    expect(cartao.find('[data-titulo-da-ligacao]').text()).toBe(
      CONVERSA.ATENDIDA_POR.replace('{nome}', 'Bia')
    );
    expect(cartao.find('[data-selo-agente-ia]').exists()).toBe(true);
  });

  it('traz o que foi dito e o resumo, sem gravação', () => {
    const falas = montar(DA_AGENTE).findComponent(FalasAoVivo);

    expect(falas.exists()).toBe(true);
    expect(falas.props('encerrada')).toBe(true);
    expect(falas.props('doServidor')).toEqual(FALAS);
    expect(falas.props('resumo')).toEqual(DA_AGENTE.resumo);
    expect(falas.props('callId')).toBe('wacid.123');
  });

  it('a ligação que uma pessoa atendeu continua como era', () => {
    const cartao = montar({ status: 'completed', direction: 'incoming' });

    expect(cartao.find('[data-titulo-da-ligacao]').text()).toBe(
      canal.CONVERSA_CANAL.LIGACAO.VOZ_RECEBIDA
    );
    expect(cartao.find('[data-selo-agente-ia]').exists()).toBe(false);
    expect(cartao.findComponent(FalasAoVivo).exists()).toBe(false);
  });
});

describe('a gravação da ligação da porta oficial (#3759)', () => {
  const GRAVADA = {
    ...DA_AGENTE,
    recordingUrl: 'https://s3.test/ligacao.mp3',
    gravacao: { estado: 'pronta' },
    falas: [{ lado: 'cliente', texto: 'Quero um seguro viagem', t: 3 }],
  };
  const anexos = [{ fileType: 'audio' }];

  it('fica no cartão, com o player, o resumo e as falas com o tempo, como na WAHA', () => {
    expect(
      ligacaoDaCloudNoCartao({ chamada: GRAVADA, enviada: false, anexos })
    ).toBe(true);

    const gravacao = montar(GRAVADA).findComponent(GravacaoDaLigacao);
    expect(gravacao.props('call')).toEqual(GRAVADA);
    expect(gravacao.props('quemAtendeu')).toBe('Bia');
  });

  it('a que uma pessoa atendeu e o navegador gravou continua no balão do Chatwoot', () => {
    expect(
      ligacaoDaCloudNoCartao({
        chamada: { status: 'completed', direction: 'incoming' },
        enviada: false,
        anexos,
      })
    ).toBe(false);
  });
});

describe('resumoDaLigacaoDaCloud com a agente de IA (#3759)', () => {
  it('leva a agente, a duração e a ligação para as falas', () => {
    expect(resumoDaLigacaoDaCloud(DA_AGENTE, false)).toMatchObject({
      resultado: 'accepted',
      agenteIa: true,
      encerrada: true,
      agente: 'Bia',
      duracao: 95,
      callId: 'wacid.123',
    });
  });

  it('a agente conversou e a Meta encerrou com motivo de falha: continua atendida, com as falas', () => {
    expect(
      resumoDaLigacaoDaCloud({ ...DA_AGENTE, status: 'failed' }, false)
    ).toMatchObject({ resultado: 'accepted', agenteIa: true });
    expect(
      resumoDaLigacaoDaCloud(
        { ...DA_AGENTE, status: 'failed', durationSeconds: 0 },
        false
      )
    ).toMatchObject({ resultado: 'missed' });
  });

  it('sem a agente, nada muda', () => {
    expect(
      resumoDaLigacaoDaCloud({ status: 'completed' }, false)
    ).toStrictEqual({
      resultado: 'accepted',
      video: false,
      quando: null,
      deSaida: false,
    });
  });
});
