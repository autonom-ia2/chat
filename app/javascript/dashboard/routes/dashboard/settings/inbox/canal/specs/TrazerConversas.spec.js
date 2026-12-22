// #4012 — a parte "Trazer conversas" do Instagram: cada situação das perguntas prontas mostra se elas estão no Instagram, o
// que houve e o próximo passo; quem só pode ver lê sem os botões.
import { mount, flushPromises } from '@vue/test-utils';
import { createStore } from 'vuex';
import { withFullI18n } from 'test-i18n';
import InboxesAPI from 'dashboard/api/inboxes';
import TrazerConversas from '../TrazerConversas.vue';

withFullI18n('pt_BR');

const guardas = vi.hoisted(() => ({ sair: null }));
vi.mock('vue-router', () => ({
  useRoute: () => ({ params: { accountId: 1 } }),
  useRouter: () => ({ push: vi.fn() }),
  onBeforeRouteLeave: guarda => {
    guardas.sair = guarda;
  },
  onBeforeRouteUpdate: () => {},
}));
vi.mock('dashboard/api/inboxes', () => ({
  default: {
    perguntasDoInstagram: vi.fn(),
    conferirPerguntasDoInstagram: vi.fn(),
    escreverPerguntasDoInstagram: vi.fn(),
    publicarPerguntasDoInstagram: vi.fn(),
    ficarComAsDoInstagram: vi.fn(),
    tirarPerguntasDoInstagram: vi.fn(),
    linkDoInstagram: vi.fn(),
  },
}));

const DELA = ['Vocês entregam aqui?', 'Quais tamanhos têm?'];
const DE_LA = ['Onde fica a loja?', 'Posso reservar?', 'Que horas abre?'];
const COMPRIDA = 'a'.repeat(93);

const estado = (campos = {}) => ({
  estado: 'rascunho',
  no_instagram: [],
  daqui: DELA,
  de_antes: [],
  sugestao: [],
  origem: 'agente',
  recusas: 0,
  falta_escrever: false,
  agente: { nome: 'Clara', escreve: true, da_para_ter: false },
  pode_escrever: true,
  leitura: 'ok',
  ...campos,
});
const SEM_AGENTE = {
  agente: { nome: null, escreve: false, da_para_ter: true },
  origem: 'gerais',
};
const responde = (nome, data) => InboxesAPI[nome].mockResolvedValue({ data });
const falha = nome => InboxesAPI[nome].mockRejectedValue(new Error('rede'));

const montar = async ({
  dados = estado(),
  permissoes = ['administrator'],
  caixa = {},
} = {}) => {
  if (dados) responde('conferirPerguntasDoInstagram', dados);
  // O cartão do link tem o spec dele (LinkDoDireto.spec.js).
  falha('linkDoInstagram');
  const store = createStore({
    getters: {
      getCurrentAccountId: () => 1,
      getCurrentUser: () => ({
        id: 1,
        accounts: [{ id: 1, permissions: permissoes }],
      }),
      'globalConfig/get': () => ({}),
      'accounts/getAccount': () => () => ({ id: 1, name: 'Loja Exemplo' }),
    },
  });
  store.dispatch = vi.fn();
  const wrapper = mount(TrazerConversas, {
    props: {
      inbox: {
        id: 9,
        name: 'Instagram Loja Exemplo',
        provider_name: 'lojaexemplo',
        channel_type: 'Channel::Instagram',
        ...caixa,
      },
    },
    attachTo: document.body,
    global: {
      plugins: [store],
      provide: { canalQuemMuda: 'Ana Souza' },
      stubs: {
        'router-link': { props: ['to'], template: '<a><slot /></a>' },
        TeleportWithDirection: { template: '<div><slot /></div>' },
      },
    },
  });
  await flushPromises();
  return { wrapper, store };
};
const tocar = async (wrapper, seletor) => {
  await wrapper.find(seletor).trigger('click');
  await flushPromises();
};
const cartao = wrapper => wrapper.find('[data-perguntas-prontas]');
const telaAtual = wrapper => cartao(wrapper).attributes('data-tela');

describe('TrazerConversas', () => {
  beforeEach(() => {
    vi.useFakeTimers();
    HTMLDialogElement.prototype.showModal = vi.fn();
    HTMLDialogElement.prototype.close = vi.fn();
  });
  afterEach(() => {
    vi.useRealTimers();
    vi.resetAllMocks();
    document.body.innerHTML = '';
  });

  it('shows what the agent wrote, not on Instagram yet, and publishes only on a tap', async () => {
    const { wrapper } = await montar();
    expect(telaAtual(wrapper)).toBe('sugestao');
    expect(wrapper.find('[data-etiqueta]').text()).toBe(
      'Ainda não está no Instagram'
    );
    expect(wrapper.find('[data-introducao]').text()).toContain('Clara');
    expect(wrapper.find('[data-no-lugar]').exists()).toBe(true);
    expect(InboxesAPI.publicarPerguntasDoInstagram).not.toHaveBeenCalled();

    responde(
      'publicarPerguntasDoInstagram',
      estado({ estado: 'publicando', origem: 'dono' })
    );
    responde(
      'perguntasDoInstagram',
      estado({ estado: 'publicada', origem: 'dono', no_instagram: DELA })
    );
    await tocar(wrapper, '[data-mostrar]');
    expect(InboxesAPI.publicarPerguntasDoInstagram).toHaveBeenCalledWith(
      9,
      DELA
    );
    expect(wrapper.find('[data-mostrando]').attributes('aria-busy')).toBe(
      'true'
    );

    await vi.advanceTimersByTimeAsync(2000);
    expect(wrapper.find('[data-pronto]').exists()).toBe(true);
    expect(wrapper.find('[data-etiqueta]').text()).toBe('No Instagram');
  });

  it('asks the AI to write the first ones, once, and keeps the general ones when it cannot', async () => {
    responde('escreverPerguntasDoInstagram', estado({ daqui: DELA }));
    const { wrapper } = await montar({
      dados: estado({ falta_escrever: true, daqui: ['Quanto custa?'] }),
    });
    expect(InboxesAPI.escreverPerguntasDoInstagram).toHaveBeenCalledTimes(1);
    expect(cartao(wrapper).text()).toContain(DELA[0]);
    wrapper.unmount();

    falha('escreverPerguntasDoInstagram');
    const { wrapper: semIa } = await montar({
      dados: estado({
        falta_escrever: true,
        daqui: ['Quanto custa?'],
        origem: 'gerais',
      }),
    });
    expect(cartao(semIa).text()).toContain('Quanto custa?');
  });

  it('without an agent, says the team answers and offers one', async () => {
    const { wrapper } = await montar({ dados: estado(SEM_AGENTE) });
    expect(wrapper.find('[data-introducao]').text()).toContain('sua equipe');
    expect(wrapper.find('[data-por-agente]').exists()).toBe(true);
    await tocar(wrapper, '[data-previa-ao-lado] [data-tocar]');
    expect(wrapper.find('[data-previa-ao-lado]').text()).toContain(
      'A conversa chega para a sua equipe.'
    );
  });

  it('asks before touching the questions the owner already has', async () => {
    const { wrapper } = await montar({
      dados: estado({ no_instagram: DE_LA }),
    });
    // O número não se separa da palavra na quebra de linha.
    expect(wrapper.find('[data-ja-tem]').text()).toContain(
      'Você já tem 3\u00a0perguntas no Instagram'
    );
    expect(cartao(wrapper).text()).toContain(DE_LA[0]);

    await tocar(wrapper, '[data-comparar]');
    expect(wrapper.find('[data-conjunto="la"]').text()).toContain(DE_LA[0]);
    expect(wrapper.find('[data-conjunto="daqui"]').text()).toContain(
      'As que Clara escreveu'
    );

    responde(
      'ficarComAsDoInstagram',
      estado({ estado: 'publicada', no_instagram: DE_LA, daqui: DE_LA })
    );
    await tocar(wrapper, '[data-conjunto="la"] button');
    expect(InboxesAPI.publicarPerguntasDoInstagram).not.toHaveBeenCalled();
    expect(telaAtual(wrapper)).toBe('no_ar');
  });

  it('edits in four fields, refuses a long one and saves only the filled ones', async () => {
    const { wrapper } = await montar({
      dados: estado({ estado: 'publicada', no_instagram: DELA }),
    });
    await tocar(wrapper, '[data-mudar]');
    const campos = wrapper.findAll('[data-campo]');
    expect(campos).toHaveLength(4);

    await campos[2].setValue(COMPRIDA);
    expect(wrapper.find('[data-comprida]').text()).toContain('93/80');
    await tocar(wrapper, '[data-salvar]');
    expect(InboxesAPI.publicarPerguntasDoInstagram).not.toHaveBeenCalled();
    expect(document.activeElement).toBe(campos[2].element);

    await campos[2].setValue('  Tem estacionamento?  ');
    falha('publicarPerguntasDoInstagram');
    await tocar(wrapper, '[data-salvar]');
    expect(wrapper.find('[data-nao-salvou]').exists()).toBe(true);
    expect(wrapper.find('[data-salvar]').text()).toBe('Tentar de novo');

    responde('publicarPerguntasDoInstagram', estado({ estado: 'publicando' }));
    await tocar(wrapper, '[data-salvar]');
    expect(InboxesAPI.publicarPerguntasDoInstagram).toHaveBeenLastCalledWith(
      9,
      [...DELA, 'Tem estacionamento?']
    );
    expect(wrapper.find('[data-mudar-perguntas]').exists()).toBe(false);
  });

  it('writes others without losing the ones on screen', async () => {
    const { wrapper } = await montar({
      dados: estado({ estado: 'publicada', no_instagram: DELA }),
    });
    await tocar(wrapper, '[data-mudar]');

    responde('escreverPerguntasDoInstagram', { escritas: [] });
    await tocar(wrapper, '[data-escrever-outras]');
    expect(wrapper.find('[data-nao-escreveu]').text()).toContain(
      'escrever nos campos'
    );
    expect(wrapper.find('[data-campo="0"]').element.value).toBe(DELA[0]);

    responde('escreverPerguntasDoInstagram', { escritas: ['Como eu pago?'] });
    await tocar(wrapper, '[data-escrever-de-novo]');
    expect(InboxesAPI.escreverPerguntasDoInstagram).toHaveBeenLastCalledWith(
      9,
      DELA
    );
    expect(wrapper.find('[data-campo="0"]').element.value).toBe(
      'Como eu pago?'
    );
    expect(cartao(wrapper).text()).toContain('Clara escreveu outras');
    await tocar(wrapper, '[data-voltar-para-antes]');
    expect(wrapper.find('[data-campo="0"]').element.value).toBe(DELA[0]);
  });

  it('goes back to the set kept before the swap', async () => {
    const { wrapper } = await montar({
      dados: estado({
        estado: 'publicada',
        no_instagram: DELA,
        de_antes: [COMPRIDA],
      }),
    });
    await tocar(wrapper, '[data-mudar]');
    await tocar(wrapper, '[data-voltar-para-antes]');
    // A que já esteve no Instagram passa mesmo comprida.
    expect(wrapper.find('[data-campo="0"]').element.value).toBe(COMPRIDA);
    expect(wrapper.find('[data-comprida]').exists()).toBe(false);
  });

  it('swaps back what was typed with the same tap', async () => {
    const { wrapper } = await montar({
      dados: estado({ estado: 'publicada', de_antes: DE_LA }),
    });
    await tocar(wrapper, '[data-mudar]');
    await wrapper.find('[data-campo="0"]').setValue('Abre no domingo?');
    const volta = () => wrapper.find('[data-voltar-para-antes]').text();
    expect(volta()).toBe('Voltar para as de antes');
    await tocar(wrapper, '[data-voltar-para-antes]');
    expect(wrapper.find('[data-campo="0"]').element.value).toBe(DE_LA[0]);
    expect(volta()).toBe('Voltar para as que eu escrevi');
    await tocar(wrapper, '[data-voltar-para-antes]');
    expect(wrapper.find('[data-campo="0"]').element.value).toBe(
      'Abre no domingo?'
    );
    expect(volta()).toBe('Voltar para as de antes');
    // Só preenche os campos: sem Salvar, nada vai ao Instagram.
    expect(InboxesAPI.publicarPerguntasDoInstagram).not.toHaveBeenCalled();
  });

  it('without typing anything, does not say the person wrote the questions', async () => {
    const { wrapper } = await montar({
      dados: estado({ estado: 'publicada', de_antes: DE_LA }),
    });
    await tocar(wrapper, '[data-mudar]');
    await tocar(wrapper, '[data-voltar-para-antes]');
    expect(wrapper.find('[data-voltar-para-antes]').text()).toBe(
      'Voltar para as de antes'
    );
  });

  it('with a single question on Instagram, speaks of one', async () => {
    const { wrapper } = await montar({
      dados: estado({ no_instagram: DE_LA.slice(0, 1) }),
    });
    const aviso = wrapper.find('[data-ja-tem]').text();
    expect(aviso).toContain('1\u00a0pergunta no Instagram');
    expect(aviso).toContain('Ela continua lá');
  });

  it('never loses what was typed, even over what the AI wrote', async () => {
    const { wrapper } = await montar({
      dados: estado({ estado: 'publicada', de_antes: DE_LA }),
    });
    const primeira = () => wrapper.find('[data-campo="0"]').element.value;
    await tocar(wrapper, '[data-mudar]');
    await wrapper.find('[data-campo="0"]').setValue('Abre no domingo?');
    await tocar(wrapper, '[data-voltar-para-antes]');
    responde('escreverPerguntasDoInstagram', { escritas: ['Como eu pago?'] });
    await tocar(wrapper, '[data-escrever-outras]');
    await wrapper.find('[data-campo="0"]').setValue('Aceita pix?');

    const vistas = [];
    for (let toque = 0; toque < 3; toque += 1) {
      // eslint-disable-next-line no-await-in-loop
      await tocar(wrapper, '[data-voltar-para-antes]');
      vistas.push(primeira());
    }
    expect(vistas).toEqual([DE_LA[0], 'Abre no domingo?', 'Aceita pix?']);
  });

  it('without an AI key, the first time is written by hand, with an example', async () => {
    const { wrapper } = await montar({
      dados: estado({ ...SEM_AGENTE, daqui: DELA, pode_escrever: false }),
    });
    await tocar(wrapper, '[data-mudar]');
    expect(wrapper.find('[data-escrever-outras]').exists()).toBe(false);
    expect(
      wrapper.findAll('[data-campo]').map(campo => campo.element.placeholder)
    ).toEqual(['', '', 'Exemplo: Vocês abrem sábado?', '']);

    responde('publicarPerguntasDoInstagram', estado({ estado: 'publicando' }));
    await wrapper.find('[data-campo="2"]').setValue('Aceita pix?');
    await tocar(wrapper, '[data-salvar]');
    expect(InboxesAPI.publicarPerguntasDoInstagram).toHaveBeenCalledWith(9, [
      ...DELA,
      'Aceita pix?',
    ]);
  });

  it('with every field blank, saving says what is missing and the AI still writes', async () => {
    const { wrapper } = await montar({
      dados: estado({ estado: 'publicada' }),
    });
    await tocar(wrapper, '[data-mudar]');
    await wrapper.find('[data-campo="0"]').setValue('');
    expect(wrapper.find('[data-sem-pergunta]').exists()).toBe(false);
    await wrapper.find('[data-campo="1"]').setValue(' ');
    expect(wrapper.find('[data-sem-pergunta]').exists()).toBe(false);
    await tocar(wrapper, '[data-salvar]');
    expect(InboxesAPI.publicarPerguntasDoInstagram).not.toHaveBeenCalled();
    const primeiro = wrapper.find('[data-campo="0"]');
    expect(wrapper.find('[data-sem-pergunta]').attributes('role')).toBe(
      'alert'
    );
    expect(document.activeElement).toBe(primeiro.element);
    expect(primeiro.attributes('aria-describedby')).toBe('falta-pergunta');

    // A IA não escreveu: as que ela apagou voltam, como o aviso diz.
    responde('escreverPerguntasDoInstagram', { escritas: [] });
    await tocar(wrapper, '[data-escrever-outras]');
    expect(wrapper.find('[data-nao-escreveu]').text()).toContain(
      'As suas continuam aqui'
    );
    expect(wrapper.find('[data-campo="0"]').element.value).toBe(DELA[0]);

    responde('escreverPerguntasDoInstagram', { escritas: ['Como eu pago?'] });
    await tocar(wrapper, '[data-escrever-de-novo]');
    expect(InboxesAPI.escreverPerguntasDoInstagram).toHaveBeenCalledWith(
      9,
      DELA
    );
    expect(wrapper.find('[data-campo="0"]').element.value).toBe(
      'Como eu pago?'
    );
  });

  it('never offers to publish when Instagram could not be read, and leads to support', async () => {
    const { wrapper } = await montar({
      dados: estado({ no_instagram: null, leitura: 'falhou' }),
    });
    expect(telaAtual(wrapper)).toBe('nao_leu');
    expect(wrapper.find('[data-mostrar]').exists()).toBe(false);
    expect(wrapper.find('[data-pedir-ajuda]').exists()).toBe(false);

    await vi.advanceTimersByTimeAsync(10000);
    expect(wrapper.find('[data-nao-leu]').text()).toContain('Ainda não');
    expect(wrapper.find('[data-pedir-ajuda]').exists()).toBe(true);

    responde('conferirPerguntasDoInstagram', estado());
    await tocar(wrapper, '[data-tentar-agora]');
    expect(telaAtual(wrapper)).toBe('sugestao');
  });

  it('says we are trying alone when they did not get in, and clears itself', async () => {
    responde('perguntasDoInstagram', estado({ estado: 'publicada' }));
    const { wrapper } = await montar({ dados: estado({ estado: 'falhou' }) });
    expect(wrapper.find('[data-nao-entrou]').exists()).toBe(true);
    await vi.advanceTimersByTimeAsync(15000);
    expect(wrapper.find('[data-pronto]').exists()).toBe(true);
  });

  it('spaces the new readings, to stay under the Meta limit of calls', async () => {
    await montar({
      dados: estado({ no_instagram: null, leitura: 'falhou' }),
    });
    await vi.advanceTimersByTimeAsync(600000);
    expect(
      InboxesAPI.conferirPerguntasDoInstagram.mock.calls.length
    ).toBeLessThan(9);
  });

  it('keeps what is being typed when a refusal arrives in the background', async () => {
    const recusada = estado({
      estado: 'recusada',
      recusas: 1,
      sugestao: ['Entrega aqui?'],
    });
    responde('perguntasDoInstagram', recusada);
    const { wrapper } = await montar({ dados: estado({ estado: 'falhou' }) });
    responde('conferirPerguntasDoInstagram', recusada);
    await tocar(wrapper, '[data-mudar]');
    await wrapper.find('[data-campo="0"]').setValue('Abre no domingo?');
    await vi.advanceTimersByTimeAsync(15000);
    expect(wrapper.find('[data-campo="0"]').element.value).toBe(
      'Abre no domingo?'
    );

    await tocar(wrapper, '[data-cancelar]');
    expect(wrapper.find('[data-recusou]').exists()).toBe(true);
  });

  it('ignores a late answer to a check asked before the owner tried again', async () => {
    let atrasada;
    InboxesAPI.perguntasDoInstagram.mockReturnValueOnce(
      new Promise(resolve => {
        atrasada = resolve;
      })
    );
    responde('publicarPerguntasDoInstagram', estado({ estado: 'publicando' }));
    const { wrapper } = await montar({ dados: estado({ estado: 'falhou' }) });
    await vi.advanceTimersByTimeAsync(15000);
    await tocar(wrapper, '[data-tentar-agora]');
    atrasada({ data: estado({ estado: 'falhou' }) });
    await flushPromises();
    expect(telaAtual(wrapper)).toBe('publicando');
  });

  it('after a refusal offers shorter ones; after the second, support', async () => {
    const { wrapper } = await montar({
      dados: estado({
        estado: 'recusada',
        recusas: 1,
        sugestao: ['Entrega aqui?'],
      }),
    });
    expect(wrapper.find('[data-recusou]').exists()).toBe(true);
    expect(wrapper.find('[data-campo="0"]').element.value).toBe(
      'Entrega aqui?'
    );
    await tocar(wrapper, '[data-voltar-para-antes]');
    expect(wrapper.find('[data-campo="0"]').element.value).toBe(DELA[0]);
    await tocar(wrapper, '[data-cancelar]');
    expect(wrapper.find('[data-mostrar]').exists()).toBe(true);
    wrapper.unmount();

    const { wrapper: deNovo } = await montar({
      dados: estado({
        estado: 'recusada',
        recusas: 2,
        sugestao: ['Entrega aqui?'],
      }),
    });
    expect(deNovo.find('[data-recusou-de-novo]').text()).toContain('de novo');
    expect(deNovo.find('[data-pedir-ajuda]').exists()).toBe(true);
    expect(deNovo.find('[data-mudar]').exists()).toBe(true);
  });

  describe('refused, with the previous ones still on Instagram', () => {
    const recusada = (campos = {}) =>
      estado({
        estado: 'recusada',
        recusas: 1,
        sugestao: ['Entrega aqui?'],
        no_instagram: DE_LA,
        ...campos,
      });

    it('finds them as soon as the refusal arrives, and says nothing before', async () => {
      responde('perguntasDoInstagram', recusada({ no_instagram: null }));
      const { wrapper } = await montar({
        dados: estado({ estado: 'publicando' }),
      });
      responde('conferirPerguntasDoInstagram', recusada());
      expect(wrapper.find('[data-as-que-continuam]').exists()).toBe(false);
      await vi.advanceTimersByTimeAsync(2000);
      expect(telaAtual(wrapper)).toBe('recusou');
      expect(wrapper.find('[data-ainda-la]').text()).toContain(
        'As perguntas de antes continuam no Instagram'
      );
    });

    it('reads again on the tap, shows which ones leave and removes them, keeping the draft', async () => {
      const { wrapper } = await montar({ dados: recusada() });
      await wrapper.find('[data-campo="0"]').setValue('Abre no domingo?');
      responde(
        'conferirPerguntasDoInstagram',
        recusada({ no_instagram: [DE_LA[0]] })
      );
      await tocar(wrapper, '[data-tirar]');
      expect(InboxesAPI.conferirPerguntasDoInstagram).toHaveBeenCalledTimes(2);
      expect(InboxesAPI.tirarPerguntasDoInstagram).not.toHaveBeenCalled();
      expect(HTMLDialogElement.prototype.showModal).toHaveBeenCalled();
      expect(wrapper.find('[data-ainda-la]').text()).toContain(
        'A pergunta de antes continua'
      );

      // Trocaram com a janela aberta: mostra as novas e pede para confirmar de novo.
      InboxesAPI.tirarPerguntasDoInstagram.mockRejectedValueOnce(
        Object.assign(new Error('422'), {
          response: { status: 422, data: { error: 'mudaram' } },
        })
      );
      responde('conferirPerguntasDoInstagram', recusada());
      wrapper.findComponent({ name: 'ConfirmarTirar' }).vm.$emit('tirar');
      await flushPromises();
      expect(InboxesAPI.tirarPerguntasDoInstagram).toHaveBeenLastCalledWith(9, [
        DE_LA[0],
      ]);
      expect(wrapper.findComponent({ name: 'ConfirmarTirar' }).props()).toEqual(
        {
          perguntas: DE_LA,
          tirando: false,
          mudaram: true,
        }
      );

      responde('tirarPerguntasDoInstagram', recusada({ no_instagram: [] }));
      const janela = wrapper.findComponent({ name: 'ConfirmarTirar' });
      janela.vm.$emit('tirar');
      await flushPromises();
      expect(wrapper.find('[data-saiu]').exists()).toBe(true);
      expect(wrapper.find('[data-ainda-la]').exists()).toBe(false);
      expect(wrapper.find('[data-recusou]').exists()).toBe(true);
      expect(wrapper.find('[data-campo="0"]').element.value).toBe(
        'Abre no domingo?'
      );
    });

    it('also after the second refusal; without confirmation, says it does not know and tries again', async () => {
      const { wrapper } = await montar({ dados: recusada({ recusas: 2 }) });
      expect(wrapper.find('[data-recusou-de-novo]').exists()).toBe(true);
      expect(wrapper.find('[data-etiqueta]').exists()).toBe(false);
      await tocar(wrapper, '[data-tirar]');
      falha('tirarPerguntasDoInstagram');
      responde('perguntasDoInstagram', recusada({ no_instagram: null }));
      wrapper.findComponent({ name: 'ConfirmarTirar' }).vm.$emit('tirar');
      await flushPromises();
      expect(wrapper.find('[data-falha]').text()).toContain('não sabemos');
      expect(wrapper.find('[data-ainda-la]').exists()).toBe(false);

      await tocar(wrapper, '[data-mudar]');
      expect(wrapper.find('[data-as-que-continuam]').isVisible()).toBe(false);
      await tocar(wrapper, '[data-cancelar]');
      expect(wrapper.find('[data-falha]').isVisible()).toBe(true);
      expect(wrapper.find('[data-ainda-la]').exists()).toBe(false);

      responde(
        'tirarPerguntasDoInstagram',
        recusada({ recusas: 2, no_instagram: [] })
      );
      await tocar(wrapper, '[data-tentar-de-novo]');
      expect(wrapper.find('[data-saiu]').exists()).toBe(true);
      expect(wrapper.find('[data-etiqueta]').text()).toContain('Ainda não');
    });

    it('after canceling the shorter ones, does not say the refused ones are seen there', async () => {
      const { wrapper } = await montar({ dados: recusada() });
      await tocar(wrapper, '[data-cancelar]');
      expect(wrapper.find('[data-mostrar]').exists()).toBe(true);
      expect(wrapper.find('[data-ainda-la]').exists()).toBe(true);
      expect(cartao(wrapper).text()).not.toContain('vê estas perguntas');
      // Continua dizendo que foram recusadas, e mudar vem primeiro.
      expect(wrapper.find('[data-recusadas]').text()).toContain('não aceitou');
      expect(wrapper.find('[data-no-lugar]').exists()).toBe(false);
      expect(wrapper.findAll('[data-mudar]')).toHaveLength(1);
      expect(wrapper.find('[data-mudar] ~ [data-mostrar]').exists()).toBe(true);
    });

    it('could not see what is there: opens nothing and offers to try again', async () => {
      const { wrapper } = await montar({ dados: recusada() });
      falha('conferirPerguntasDoInstagram');
      await tocar(wrapper, '[data-tirar]');
      expect(HTMLDialogElement.prototype.showModal).not.toHaveBeenCalled();
      expect(wrapper.find('[data-falha]').text()).toContain('Nada mudou lá');

      // Desta vez o servidor respondeu, e foi o Instagram que não.
      responde(
        'conferirPerguntasDoInstagram',
        recusada({ no_instagram: null, leitura: 'falhou' })
      );
      await tocar(wrapper, '[data-tentar-de-novo]');
      expect(wrapper.find('[data-falha]').text()).toContain('Nada mudou lá');
      responde('conferirPerguntasDoInstagram', recusada());
      await vi.advanceTimersByTimeAsync(60000);
      expect(wrapper.find('[data-falha]').exists()).toBe(false);
      expect(wrapper.find('[data-ainda-la]').exists()).toBe(true);
      responde(
        'conferirPerguntasDoInstagram',
        recusada({ no_instagram: null, leitura: 'falhou' })
      );
      await tocar(wrapper, '[data-tirar]');

      responde('conferirPerguntasDoInstagram', recusada({ no_instagram: [] }));
      await tocar(wrapper, '[data-tentar-de-novo]');
      expect(wrapper.find('[data-saiu]').exists()).toBe(true);
    });

    it('shows nothing when none is there, or to who can only see', async () => {
      const { wrapper } = await montar({
        dados: recusada({ no_instagram: [] }),
      });
      expect(wrapper.find('[data-tirar]').exists()).toBe(false);
      wrapper.unmount();

      const { wrapper: soVer } = await montar({
        dados: recusada(),
        permissoes: ['agent'],
      });
      expect(soVer.find('[data-as-que-continuam]').exists()).toBe(false);
    });
  });

  it('lets the owner choose when someone changed them elsewhere', async () => {
    const { wrapper } = await montar({
      dados: estado({
        estado: 'mudou_fora',
        no_instagram: DE_LA,
        origem: 'dono',
      }),
    });
    expect(wrapper.find('[data-mudou-fora]').exists()).toBe(true);
    responde('publicarPerguntasDoInstagram', estado({ estado: 'publicando' }));
    await tocar(wrapper, '[data-conjunto="daqui"] button');
    expect(InboxesAPI.publicarPerguntasDoInstagram).toHaveBeenCalledWith(
      9,
      DELA
    );
  });

  it('takes them off after asking, and says when it could not', async () => {
    const { wrapper } = await montar({
      dados: estado({ estado: 'publicada', no_instagram: DELA }),
    });
    InboxesAPI.tirarPerguntasDoInstagram.mockRejectedValue(
      Object.assign(new Error('422'), {
        response: { status: 422, data: { error: 'continuam' } },
      })
    );
    await tocar(wrapper, '[data-tirar]');
    expect(InboxesAPI.tirarPerguntasDoInstagram).not.toHaveBeenCalled();
    await tocar(wrapper, '[data-confirmar-tirar]');
    expect(wrapper.find('[data-falha="TIRANDO.CONTINUAM"]').text()).toContain(
      'continuam no Instagram'
    );

    let responder;
    InboxesAPI.tirarPerguntasDoInstagram.mockReturnValue(
      new Promise(resolve => {
        responder = resolve;
      })
    );
    await tocar(wrapper, '[data-tentar-de-novo]');
    expect(wrapper.find('[data-tentar-de-novo]').attributes('aria-busy')).toBe(
      'true'
    );
    responder({ data: estado({ estado: 'retirada', origem: 'dono' }) });
    await flushPromises();
    expect(wrapper.find('[data-falha]').exists()).toBe(false);
    expect(wrapper.find('[data-saiu]').exists()).toBe(true);
    expect(wrapper.find('[data-etiqueta]').text()).toBe('Fora do Instagram');
    expect(wrapper.find('[data-mostrar]').text()).toBe('Mostrar de novo');
  });

  it('changed elsewhere before removing: shows the new ones, or says it could not see them', async () => {
    const { wrapper } = await montar({
      dados: estado({ estado: 'publicada', no_instagram: DELA }),
    });
    InboxesAPI.tirarPerguntasDoInstagram.mockRejectedValue(
      Object.assign(new Error('422'), {
        response: { status: 422, data: { error: 'mudaram' } },
      })
    );
    falha('conferirPerguntasDoInstagram');
    await tocar(wrapper, '[data-confirmar-tirar]');
    expect(wrapper.find('[data-falha="TIRANDO.NAO_VIU"]').exists()).toBe(true);

    responde(
      'conferirPerguntasDoInstagram',
      estado({ estado: 'mudou_fora', no_instagram: DE_LA, origem: 'dono' })
    );
    await tocar(wrapper, '[data-tentar-de-novo]');
    expect(telaAtual(wrapper)).toBe('mudou_fora');
    expect(wrapper.find('[data-falha]').exists()).toBe(false);
  });

  it('published by another tab while confirming: keeps asking, with the new ones', async () => {
    const { wrapper } = await montar({
      dados: estado({ estado: 'publicada', no_instagram: DELA }),
    });
    InboxesAPI.tirarPerguntasDoInstagram.mockRejectedValue(
      Object.assign(new Error('422'), {
        response: { status: 422, data: { error: 'mudaram' } },
      })
    );
    responde(
      'conferirPerguntasDoInstagram',
      estado({ estado: 'publicada', no_instagram: DE_LA, daqui: DE_LA })
    );
    await tocar(wrapper, '[data-confirmar-tirar]');
    expect(InboxesAPI.tirarPerguntasDoInstagram).toHaveBeenCalledWith(9, DELA);
    expect(HTMLDialogElement.prototype.close).not.toHaveBeenCalled();
    const janela = wrapper.findComponent({ name: 'ConfirmarTirar' });
    expect(janela.props()).toMatchObject({ perguntas: DE_LA, mudaram: true });

    // Também quando a troca aparece só ao tentar de novo.
    falha('tirarPerguntasDoInstagram');
    responde('perguntasDoInstagram', estado({ estado: 'publicada' }));
    await tocar(wrapper, '[data-confirmar-tirar]');
    expect(wrapper.find('[data-falha]').exists()).toBe(true);
    InboxesAPI.tirarPerguntasDoInstagram.mockRejectedValue(
      Object.assign(new Error('422'), {
        response: { status: 422, data: { error: 'mudaram' } },
      })
    );
    responde(
      'conferirPerguntasDoInstagram',
      estado({ estado: 'publicada', no_instagram: DELA })
    );
    HTMLDialogElement.prototype.showModal.mockClear();
    await tocar(wrapper, '[data-tentar-de-novo]');
    expect(HTMLDialogElement.prototype.showModal).toHaveBeenCalled();
    expect(janela.props()).toMatchObject({ perguntas: DELA, mudaram: true });
  });

  it('slows down when a publication takes too long', async () => {
    responde('perguntasDoInstagram', estado({ estado: 'publicando' }));
    await montar({ dados: estado({ estado: 'publicando' }) });
    await vi.advanceTimersByTimeAsync(60000);
    expect(InboxesAPI.perguntasDoInstagram).toHaveBeenCalledTimes(30);
    await vi.advanceTimersByTimeAsync(60000);
    expect(InboxesAPI.perguntasDoInstagram).toHaveBeenCalledTimes(34);
  });

  it('when the answer is lost, says they are off only if they are, and otherwise claims nothing', async () => {
    const { wrapper } = await montar({
      dados: estado({ estado: 'publicada', no_instagram: DELA }),
    });
    falha('tirarPerguntasDoInstagram');
    responde('perguntasDoInstagram', estado({ estado: 'publicada' }));
    await tocar(wrapper, '[data-confirmar-tirar]');
    const aviso = wrapper.find('[data-falha="TIRANDO.SEM_SABER"]');
    expect(aviso.text()).toContain('Ainda não sabemos');
    expect(aviso.text()).not.toContain('continuam');
    // Nem a etiqueta, nem quem responde: nada na tela diz que elas estão lá, nem depois de abrir e cancelar a mudança.
    const afirma = () =>
      [
        '[data-etiqueta]',
        '[data-quem-responde]',
        '[data-previa-ao-lado]',
      ].filter(parte => wrapper.find(parte).exists());
    expect(afirma()).toEqual([]);
    await tocar(wrapper, '[data-mudar]');
    await tocar(wrapper, '[data-cancelar]');
    expect(afirma()).toEqual([]);

    responde('perguntasDoInstagram', estado({ estado: 'retirada' }));
    await tocar(wrapper, '[data-tentar-de-novo]');
    expect(wrapper.find('[data-falha]').exists()).toBe(false);
    expect(wrapper.find('[data-saiu]').exists()).toBe(true);
  });

  it('when the login falls while publishing, stops waiting and leads to signing in', async () => {
    responde(
      'perguntasDoInstagram',
      estado({ estado: 'falhou', entrar: true })
    );
    const { wrapper } = await montar({
      dados: estado({ estado: 'publicando' }),
    });
    await vi.advanceTimersByTimeAsync(2000);
    expect(telaAtual(wrapper)).toBe('caiu');
    await vi.advanceTimersByTimeAsync(60000);
    expect(InboxesAPI.perguntasDoInstagram).toHaveBeenCalledTimes(1);
  });

  it('when the login fell, leads to signing in instead of trying again for nothing', async () => {
    const { wrapper } = await montar({
      dados: estado({ estado: 'publicada', no_instagram: DELA }),
    });
    InboxesAPI.tirarPerguntasDoInstagram.mockRejectedValue(
      Object.assign(new Error('422'), {
        response: { status: 422, data: { error: 'entrar' } },
      })
    );
    await tocar(wrapper, '[data-confirmar-tirar]');
    expect(wrapper.find('[data-falha]').exists()).toBe(false);
    expect(telaAtual(wrapper)).toBe('caiu');
    expect(InboxesAPI.perguntasDoInstagram).not.toHaveBeenCalled();
  });

  it('with the login down, only reads what we keep and asks for the channel again', async () => {
    responde(
      'perguntasDoInstagram',
      estado({ estado: 'publicada', origem: 'dono' })
    );
    const { wrapper } = await montar({
      dados: null,
      caixa: { reauthorization_required: true },
    });
    expect(InboxesAPI.conferirPerguntasDoInstagram).not.toHaveBeenCalled();
    expect(cartao(wrapper).text()).toContain(DELA[0]);
    expect(cartao(wrapper).find('[data-mudar], [data-tirar]').exists()).toBe(
      false
    );
    wrapper.unmount();

    const { store } = await montar({ dados: estado({ leitura: 'entrar' }) });
    expect(store.dispatch).toHaveBeenCalledWith('inboxes/get');
  });

  it('who can only view reads it without the buttons', async () => {
    const { wrapper } = await montar({ permissoes: ['inbox_view'] });
    expect(wrapper.find('[data-so-ver-fora]').text()).toContain('Ana Souza');
    expect(cartao(wrapper).find('button').exists()).toBe(false);
    wrapper.unmount();

    const { wrapper: comAsDeLa } = await montar({
      permissoes: ['inbox_view'],
      dados: estado({ no_instagram: DE_LA }),
    });
    expect(cartao(comAsDeLa).text()).toContain(DE_LA[0]);
    expect(comAsDeLa.find('[data-ja-tem]').exists()).toBe(false);
    expect(cartao(comAsDeLa).find('button').exists()).toBe(false);
  });

  it('asks before leaving with changes, and saving leaves', async () => {
    const { wrapper } = await montar({
      dados: estado({ estado: 'publicada', no_instagram: DELA }),
    });
    const sair = () => guardas.sair({ fullPath: '/a' }, { fullPath: '/b' });
    expect(sair()).toBe(true);
    await tocar(wrapper, '[data-mudar]');
    expect(sair()).toBe(true);
    await wrapper.find('[data-campo="0"]').setValue('Outra?');

    let decisao = sair();
    await tocar(wrapper, '[data-continuar-aqui]');
    expect(await decisao).toBe(false);

    responde('publicarPerguntasDoInstagram', estado({ estado: 'publicando' }));
    decisao = sair();
    await tocar(wrapper, '[data-salvar-e-sair]');
    expect(await decisao).toBe(true);
  });
});
