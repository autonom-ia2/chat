import { mount, flushPromises } from '@vue/test-utils';
import LigacoesWahaAPI from 'dashboard/api/ligacoesWaha';
import LigacoesDaCaixa from '../LigacoesDaCaixa.vue';
import LigacoesDaCaixaVisual from '../LigacoesDaCaixaVisual.vue';
import ptBR from 'dashboard/i18n/locale/pt_BR/ligacaoNoPainel.json';
import en from 'dashboard/i18n/locale/en/ligacaoNoPainel.json';

// #3530: quem veio da linha "Ligações" de um agente traz `voltar` e `nome` na query.
const rota = { query: {}, params: { accountId: '1' } };
const push = vi.fn();
const { alerta } = vi.hoisted(() => ({ alerta: vi.fn() }));
vi.mock('dashboard/composables', () => ({ useAlert: alerta }));
vi.mock('vue-router', () => ({
  useRoute: () => rota,
  useRouter: () => ({ push }),
}));

vi.mock('dashboard/api/ligacoesWaha', () => ({
  default: { chave: vi.fn(), mudarChave: vi.fn(), mudarLimite: vi.fn() },
}));

const CHAVE = {
  disponivel: true,
  motivo: null,
  ligada: true,
  pode_mudar: true,
  liga: true,
  limite_por_dia: 20,
  feitas_hoje: 3,
};

describe('LigacoesDaCaixa: o limite de ligações por dia (#3509)', () => {
  let wrapper;
  const visual = () => wrapper.findComponent(LigacoesDaCaixaVisual);

  beforeEach(async () => {
    vi.useFakeTimers();
    vi.clearAllMocks();
    LigacoesWahaAPI.chave.mockResolvedValue({ data: CHAVE });
    wrapper = mount(LigacoesDaCaixa, {
      props: { inbox: { id: 7 } },
      global: { stubs: { LigacoesDaCaixaVisual: true, Spinner: true } },
    });
    await flushPromises();
  });

  afterEach(() => {
    wrapper.unmount();
    vi.useRealTimers();
  });

  it('vários toques no + e no −: a tela muda na hora e o servidor recebe só o último, uma vez', async () => {
    LigacoesWahaAPI.mudarLimite.mockResolvedValue({
      data: { ...CHAVE, limite_por_dia: 23 },
    });

    visual().vm.$emit('mudarLimite', 21);
    visual().vm.$emit('mudarLimite', 22);
    visual().vm.$emit('mudarLimite', 23);
    await flushPromises();
    expect(visual().props('limitePorDia')).toBe(23);
    expect(LigacoesWahaAPI.mudarLimite).not.toHaveBeenCalled();

    vi.advanceTimersByTime(600);
    await flushPromises();

    expect(LigacoesWahaAPI.mudarLimite).toHaveBeenCalledTimes(1);
    expect(LigacoesWahaAPI.mudarLimite).toHaveBeenCalledWith(7, 23);
    expect(visual().props('limiteSalvo')).toBe(true);
  });

  it('um pedido por vez: o número escolhido durante o envio vai depois, e é o que fica', async () => {
    let responder;
    LigacoesWahaAPI.mudarLimite
      .mockReturnValueOnce(
        new Promise(resolve => {
          responder = resolve;
        })
      )
      .mockResolvedValueOnce({ data: { ...CHAVE, limite_por_dia: 30 } });

    visual().vm.$emit('mudarLimite', 25);
    vi.advanceTimersByTime(600);
    visual().vm.$emit('mudarLimite', 30);
    vi.advanceTimersByTime(600);
    expect(LigacoesWahaAPI.mudarLimite).toHaveBeenCalledTimes(1);

    responder({ data: { ...CHAVE, limite_por_dia: 25 } });
    await flushPromises();

    expect(LigacoesWahaAPI.mudarLimite).toHaveBeenCalledTimes(2);
    expect(LigacoesWahaAPI.mudarLimite).toHaveBeenLastCalledWith(7, 30);
    expect(visual().props('limitePorDia')).toBe(30);
  });

  it('não gravou: o número volta ao do servidor e a tela oferece Tentar de novo', async () => {
    LigacoesWahaAPI.mudarLimite
      .mockRejectedValueOnce(new Error('rede'))
      .mockResolvedValueOnce({ data: { ...CHAVE, limite_por_dia: 21 } });

    visual().vm.$emit('mudarLimite', 21);
    vi.advanceTimersByTime(600);
    await flushPromises();

    expect(visual().props('limitePorDia')).toBe(20);
    expect(visual().props('limiteNaoSalvo')).toBe(true);

    visual().vm.$emit('tentarSalvarLimite');
    vi.advanceTimersByTime(600);
    await flushPromises();

    expect(LigacoesWahaAPI.mudarLimite).toHaveBeenLastCalledWith(7, 21);
    expect(visual().props('limiteNaoSalvo')).toBe(false);
    expect(visual().props('limitePorDia')).toBe(21);
  });

  it.each([
    ['pt_BR', ptBR, 'erro', 'Tentar de novo'],
    ['en', en, 'error', 'Try again'],
  ])(
    'o aviso (%s) diz o que fazer, sem a palavra "erro"',
    (_, catalogo, palavra, botao) => {
      const aviso = catalogo.LIGACAO_NO_PAINEL.CAIXA.LIMITE_NAO_SALVO;
      expect(aviso.toLowerCase()).not.toContain(palavra);
      expect(aviso).toContain(botao);
    }
  );
});

describe('LigacoesDaCaixa: quem veio das ligações de um agente (#3530)', () => {
  afterEach(() => {
    rota.query = {};
  });

  it('diz de onde a pessoa veio e o botão volta para a página do agente', async () => {
    rota.query = { voltar: '/app/accounts/1/agents/7', nome: 'Bia' };
    LigacoesWahaAPI.chave.mockResolvedValue({
      data: { ...CHAVE, ligada: false },
    });
    const wrapper = mount(LigacoesDaCaixa, {
      props: { inbox: { id: 7 } },
      global: { stubs: { LigacoesDaCaixaVisual: true, Spinner: true } },
    });
    await flushPromises();

    expect(wrapper.find('[data-veio-do-agente]').exists()).toBe(true);
    await wrapper.get('[data-voltar-para-o-agente]').trigger('click');
    expect(push).toHaveBeenCalledWith('/app/accounts/1/agents/7');
    wrapper.unmount();
  });

  // DA, 12/12: com a caixa ainda sem ligações no servidor, a faixa não manda ativar o que não existe.
  it('com a caixa ainda sem ligações no servidor, a faixa diz que depende da equipe', async () => {
    rota.query = { voltar: '/app/accounts/1/agents/7', nome: 'Bia' };
    LigacoesWahaAPI.chave.mockResolvedValue({
      data: { ...CHAVE, ligada: false, disponivel: false },
    });
    const wrapper = mount(LigacoesDaCaixa, {
      props: { inbox: { id: 7 } },
      global: { stubs: { LigacoesDaCaixaVisual: true, Spinner: true } },
    });
    await flushPromises();

    expect(wrapper.get('[data-veio-do-agente]').text()).toContain(
      'VEIO_PENDENTE'
    );
    wrapper.unmount();
  });

  it('sem a volta do painel, não mostra a faixa', async () => {
    rota.query = { voltar: 'https://fora.example/x', nome: 'Bia' };
    LigacoesWahaAPI.chave.mockResolvedValue({ data: CHAVE });
    const wrapper = mount(LigacoesDaCaixa, {
      props: { inbox: { id: 7 } },
      global: { stubs: { LigacoesDaCaixaVisual: true, Spinner: true } },
    });
    await flushPromises();

    expect(wrapper.find('[data-veio-do-agente]').exists()).toBe(false);
    wrapper.unmount();
  });

  it('a volta para outra conta não vale', async () => {
    rota.query = { voltar: '/app/accounts/2/agents/7', nome: 'Bia' };
    LigacoesWahaAPI.chave.mockResolvedValue({ data: CHAVE });
    const wrapper = mount(LigacoesDaCaixa, {
      props: { inbox: { id: 7 } },
      global: { stubs: { LigacoesDaCaixaVisual: true, Spinner: true } },
    });
    await flushPromises();

    expect(wrapper.find('[data-veio-do-agente]').exists()).toBe(false);
    wrapper.unmount();
  });

  const ligarACaixa = async (chegouLigada, query = {}) => {
    rota.query = { voltar: '/app/accounts/1/agents/7', nome: 'Bia', ...query };
    LigacoesWahaAPI.chave.mockResolvedValue({
      data: { ...CHAVE, ligada: chegouLigada },
    });
    LigacoesWahaAPI.mudarChave.mockResolvedValue({
      data: { ...CHAVE, ligada: true },
    });
    const wrapper = mount(LigacoesDaCaixa, {
      props: { inbox: { id: 7 } },
      global: { stubs: { LigacoesDaCaixaVisual: true, Spinner: true } },
    });
    await flushPromises();
    push.mockClear();
    if (chegouLigada) {
      wrapper.findComponent(LigacoesDaCaixaVisual).vm.$emit('alternar');
      await flushPromises();
    }
    wrapper.findComponent(LigacoesDaCaixaVisual).vm.$emit('alternar');
    await flushPromises();
    wrapper.unmount();
  };

  it('ligou a caixa que chegou desligada: volta sozinho para o agente', async () => {
    await ligarACaixa(false);
    expect(push).toHaveBeenCalledWith('/app/accounts/1/agents/7');
  });

  // Codex, 12/12: o agente pode estar parado ou sem chave; quem já tinha a regra ligada só ouve que as ligações voltaram.
  it('o agente já tinha a regra ligada: diz só que as ligações voltaram', async () => {
    alerta.mockClear();
    await ligarACaixa(false, { ja_atende: '1' });
    expect(alerta).toHaveBeenCalledWith(
      expect.stringContaining('PRONTO_DE_NOVO')
    );
  });

  it('a caixa já chegou ligada: fica na tela', async () => {
    await ligarACaixa(true);
    expect(push).not.toHaveBeenCalled();
  });
});

// #3748: no WhatsApp oficial com o celular conectado, um número atende ligações por um canal só (D3).
describe('LigacoesDaCaixa no híbrido (#3748)', () => {
  const montar = async () => {
    const wrapper = mount(LigacoesDaCaixa, {
      props: { inbox: { id: 7, whatsapp_hibrido: true }, telaNova: true },
      global: { stubs: { LigacoesDaCaixaCartao: true, Spinner: true } },
    });
    await flushPromises();
    return wrapper;
  };
  const cartao = w => w.findComponent({ name: 'LigacoesDaCaixaCartao' });

  beforeEach(() => vi.clearAllMocks());

  // #3763: 401 é quem vê a caixa pelas configurações, sem ser membro; não fica num erro que não abre. Só o 404 (a conta
  // sem ligações) avisa a parte: com as ligações existindo, o aviso de desconectar continua falando delas.
  it.each([
    [404, 1],
    [401, undefined],
    [403, undefined],
  ])(
    'sem as ligações para esta pessoa (%s): o bloco some',
    async (status, avisos) => {
      LigacoesWahaAPI.chave.mockRejectedValue({ response: { status } });
      const wrapper = await montar();
      expect(cartao(wrapper).exists()).toBe(false);
      expect(wrapper.emitted('semLigacoes')?.length).toBe(avisos);
    }
  );

  it('número já atendido por outro canal: mostra qual e troca em um toque', async () => {
    LigacoesWahaAPI.chave.mockResolvedValue({
      data: { ...CHAVE, ligada: false },
    });
    LigacoesWahaAPI.mudarChave.mockRejectedValueOnce({
      response: {
        status: 409,
        data: {
          error: 'numero_ja_atendido',
          caixa: { id: 3, nome: 'Vendas' },
          pode_trocar: true,
        },
      },
    });
    const wrapper = await montar();
    cartao(wrapper).vm.$emit('alternar');
    await flushPromises();
    expect(cartao(wrapper).props('outraCaixa')).toEqual({
      id: 3,
      nome: 'Vendas',
    });
    expect(cartao(wrapper).props('podeTrocar')).toBe(true);
    expect(cartao(wrapper).props('situacao')).toBe('desligado');

    LigacoesWahaAPI.mudarChave.mockResolvedValueOnce({
      data: { ...CHAVE, ligada: true },
    });
    cartao(wrapper).vm.$emit('trocar');
    await flushPromises();
    expect(LigacoesWahaAPI.mudarChave).toHaveBeenLastCalledWith(7, true, {
      trocar: true,
    });
    expect(cartao(wrapper).props('outraCaixa')).toBe(null);
    expect(cartao(wrapper).props('ligado')).toBe(true);
  });

  it('nada mudou (422): relê a situação e oferece tentar de novo', async () => {
    LigacoesWahaAPI.chave.mockResolvedValue({
      data: { ...CHAVE, ligada: false },
    });
    LigacoesWahaAPI.mudarChave.mockRejectedValueOnce({
      response: { status: 422, data: { error: 'not_changed' } },
    });
    const wrapper = await montar();
    cartao(wrapper).vm.$emit('alternar');
    await flushPromises();
    expect(LigacoesWahaAPI.chave).toHaveBeenCalledTimes(2);
    expect(cartao(wrapper).props('situacao')).toBe('erro');
  });
});
