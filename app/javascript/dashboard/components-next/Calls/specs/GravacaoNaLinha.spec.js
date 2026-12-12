// #3508 — embaixo de cada ligação gravada da página Ligações: o resumo com o caminho para a
// conversa, ou o que está acontecendo com a gravação.
import { flushPromises, mount } from '@vue/test-utils';
import { createStore } from 'vuex';
import { withFullI18n } from 'test-i18n';
import ptBR from 'dashboard/i18n/locale/pt_BR/ligacaoNoPainel.json';
import LigacoesWahaAPI from 'dashboard/api/ligacoesWaha';
import GravacaoNaLinha from '../GravacaoNaLinha.vue';

vi.mock('vue-router', () => ({
  useRoute: () => ({ params: { accountId: '1' } }),
}));
vi.mock('dashboard/api/ligacoesWaha', () => ({
  default: { resumir: vi.fn() },
}));

withFullI18n('pt_BR');

const TEXTO = ptBR.LIGACAO_NO_PAINEL.GRAVACAO;

const montar = call =>
  mount(GravacaoNaLinha, {
    props: {
      call: {
        id: 9,
        messageId: 77,
        conversation: { displayId: 42 },
        recordingUrl: 'https://painel/ligacao.ogg',
        ...call,
      },
    },
    global: {
      plugins: [
        createStore({
          getters: {
            'globalConfig/get': () => ({ installationName: 'Autonom.ia' }),
          },
        }),
      ],
      stubs: {
        RouterLink: {
          props: ['to'],
          template: '<a :data-to="JSON.stringify(to)"><slot /></a>',
        },
      },
    },
  });

describe('GravacaoNaLinha', () => {
  it('o resumo numa linha e o caminho para a ligação na conversa', () => {
    const wrapper = montar({
      gravacao: { estado: 'pronta' },
      resumo: { estado: 'pronto', quis: 'Quer 2 linhas.', combinado: 'Sexta.' },
    });

    expect(wrapper.get('[data-resumo-na-linha]').text()).toContain(
      'Quer 2 linhas.'
    );
    expect(wrapper.text()).toContain(`${TEXTO.COMBINADO} Sexta.`);
    expect(
      JSON.parse(wrapper.get('[data-ver-na-conversa]').attributes('data-to'))
    ).toEqual({
      name: 'inbox_conversation',
      params: { accountId: '1', conversation_id: 42 },
      query: { messageId: 77 },
    });
  });

  // #3748 (B2): o resumo da ligação feita pela empresa (com a marca `motivo`) diz o motivo de ter ligado. O resumo
  // feito antes da marca continua "Pedido:", mesmo na ligação feita.
  it('o resumo com a marca de motivo: "Motivo:" no lugar de "Pedido:"', () => {
    const resumo = { estado: 'pronto', quis: 'Confirmar a visita.' };
    const feita = montar({
      direction: 'outbound',
      gravacao: { estado: 'pronta' },
      resumo: { ...resumo, motivo: true },
    });
    expect(feita.get('[data-resumo-na-linha]').text()).toContain(
      `${TEXTO.MOTIVO} Confirmar a visita.`
    );
    const antiga = montar({
      direction: 'outbound',
      gravacao: { estado: 'pronta' },
      resumo,
    });
    expect(antiga.get('[data-resumo-na-linha]').text()).toContain(
      `${TEXTO.QUIS} Confirmar a visita.`
    );
  });

  it('a gravação a caminho e a não gravada, com a equipe avisada', () => {
    expect(
      montar({ recordingUrl: null, gravacao: { estado: 'a_caminho' } }).text()
    ).toBe(TEXTO.A_CAMINHO_CURTO);
    expect(
      montar({
        recordingUrl: null,
        gravacao: { estado: 'nao_gravada', equipeAvisada: true },
      }).text()
    ).toBe(
      'Esta ligação não foi gravada. A equipe da Autonom.ia já foi avisada.'
    );
  });

  it('o resumo que não saiu tem "Tentar de novo", e o pedido vira "sendo feito"', async () => {
    LigacoesWahaAPI.resumir.mockResolvedValue({});
    const wrapper = montar({
      gravacao: { estado: 'pronta' },
      resumo: { estado: 'nao_deu' },
    });

    await wrapper.get('[data-tentar-de-novo]').trigger('click');
    await flushPromises();

    expect(LigacoesWahaAPI.resumir).toHaveBeenCalledWith(9);
    expect(wrapper.text()).toBe(TEXTO.FAZENDO);
  });

  it('problema da chave e ligação sem gravação: nada na linha (a faixa do topo avisa)', () => {
    expect(
      montar({
        gravacao: { estado: 'pronta' },
        resumo: { estado: 'sem_chave' },
      })
        .find('[data-gravacao-na-linha]')
        .exists()
    ).toBe(false);
    expect(
      montar({ recordingUrl: null }).find('[data-gravacao-na-linha]').exists()
    ).toBe(false);
  });

  it('sem resumo (a conta já resolveu a chave): "Resumir" pede o resumo da ligação', async () => {
    LigacoesWahaAPI.resumir.mockResolvedValue({});
    const wrapper = montar({
      gravacao: { estado: 'pronta' },
      resumo: { estado: 'sem_resumo', em: 100 },
    });

    expect(wrapper.text()).toContain(TEXTO.SEM_RESUMO_CURTO);
    await wrapper.get('[data-tentar-de-novo]').trigger('click');
    await flushPromises();
    expect(wrapper.text()).toBe(TEXTO.FAZENDO);
  });

  it('o resumo que volta a não sair depois do pedido mostra de novo "Tentar de novo"', async () => {
    LigacoesWahaAPI.resumir.mockResolvedValue({});
    const wrapper = montar({
      gravacao: { estado: 'pronta' },
      resumo: { estado: 'nao_deu', em: 100 },
    });

    await wrapper.get('[data-tentar-de-novo]').trigger('click');
    await flushPromises();
    await wrapper.setProps({
      call: {
        id: 9,
        recordingUrl: 'https://painel/ligacao.ogg',
        gravacao: { estado: 'pronta' },
        resumo: { estado: 'nao_deu', em: 190 },
      },
    });

    expect(wrapper.find('[data-tentar-de-novo]').exists()).toBe(true);
  });
});
