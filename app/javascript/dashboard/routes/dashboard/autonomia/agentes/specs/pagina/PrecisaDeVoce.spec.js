import { reactive, ref } from 'vue';
import { flushPromises, mount } from '@vue/test-utils';
import GavetaOQueSabe from '../../components/pagina/GavetaOQueSabe.vue';
import UmProblemaPorVez from '../../components/pagina/UmProblemaPorVez.vue';
import { oQuePrecisaDeVoce } from '../../utils/oQuePrecisaDeVoce';
import { cenarioPrecisaDeVoce } from './cenarioPrecisaDeVoce';
import { comFila } from './filaDaPagina';

// #3672 — a página e a gaveta contam o que precisa de você numa fila só. O mesmo cenário está no AgentePage.spec.js.
const store = vi.hoisted(() => ({ dispatch: vi.fn(), state: null }));
vi.mock('dashboard/composables/store', async () => {
  const { computed } = await import('vue');
  return {
    useStore: () => store,
    useMapGetter: nome => computed(() => store.state?.[nome] ?? false),
  };
});

const AGORA = Date.parse('2026-12-11T12:00:00Z');
const MINUTO = 60 * 1000;
const ids = fila => fila.map(item => item.id);

describe('oQuePrecisaDeVoce', () => {
  it('counts each thing once, with a step on the screen, and leaves out what the system is still trying', () => {
    const { fontes, problemas, esperados } = cenarioPrecisaDeVoce(AGORA);
    expect(ids(oQuePrecisaDeVoce({ fontes, problemas, agora: AGORA }))).toEqual(
      esperados
    );
  });

  it('counts the site that is down once the new reading time passes without it', () => {
    const { fontes, problemas, esperados } = cenarioPrecisaDeVoce(AGORA);
    const depois = AGORA + 21 * MINUTO;
    expect(
      ids(oQuePrecisaDeVoce({ fontes, problemas, agora: depois }))
    ).toEqual([...esperados.slice(0, -1), 'material-3', 'material-9']);
  });

  it('never counts the addresses of a site that had nothing to read (#3665)', () => {
    const { fontes } = cenarioPrecisaDeVoce(AGORA);
    const site = fontes.find(fonte => fonte.id === 4);
    expect(oQuePrecisaDeVoce({ fontes: [site], agora: AGORA })).toEqual([]);
  });

  it('without the Fase 2, nothing: the page does not count and the drawer shows no queue', () => {
    const { fontes, problemas } = cenarioPrecisaDeVoce(AGORA);
    expect(
      oQuePrecisaDeVoce({ fontes, problemas, agora: AGORA, fase2: false })
    ).toEqual([]);
  });

  // #3675 — o material pedido para ler de novo é o sistema trabalhando: sai da fila até a leitura voltar.
  it('leaves out what is being read again', () => {
    const { fontes, problemas, esperados } = cenarioPrecisaDeVoce(AGORA);
    expect(
      ids(
        oQuePrecisaDeVoce({ fontes, problemas, agora: AGORA, relendo: [5, 2] })
      )
    ).toEqual(
      esperados.filter(id => !['site-caiu-5', 'material-2'].includes(id))
    );
  });

  it('drops the card of the pages left out once the rest of the site is being read', () => {
    const fonte = {
      id: 11,
      source_type: 'link',
      reference: 'https://loja.com.br',
      status: 'ready',
      metadata: {
        site: { lidas: [{ titulo: 'Loja', url: 'https://loja.com.br' }] },
      },
    };
    const problemas = [
      { id: 'paginas-11', tipo: 'paginas_de_fora', fontes: [11] },
    ];
    const [cartao] = oQuePrecisaDeVoce({ fontes: [fonte], problemas });
    expect(cartao.site.dominio).toBe('loja.com.br');
    expect(
      oQuePrecisaDeVoce({ fontes: [fonte], problemas, continuados: [11] })
    ).toEqual([]);
    const continuacao = {
      id: 12,
      source_type: 'link',
      status: 'processing',
      metadata: { site: { lidas: [], continua_de: 11 } },
    };
    expect(
      oQuePrecisaDeVoce({ fontes: [fonte, continuacao], problemas })
    ).toEqual([]);
  });

  // #3540 — "Mandar o resto em outro arquivo": o arquivo novo aponta o lido em parte, e o cartão daquele sai.
  it('drops the card of a file read in part once the rest comes in another file', () => {
    const manual = {
      id: 21,
      source_type: 'docx',
      reference: 'manual.docx',
      status: 'ready',
      metadata: {},
    };
    const problemas = [
      {
        id: 'paginas-21',
        tipo: 'paginas_de_fora',
        fontes: [21],
        unidade: 'parte',
      },
    ];
    expect(ids(oQuePrecisaDeVoce({ fontes: [manual], problemas }))).toEqual([
      'paginas-21',
    ]);
    expect(
      oQuePrecisaDeVoce({ fontes: [manual], problemas, continuados: [21] })
    ).toEqual([]);
    const resto = {
      id: 22,
      source_type: 'docx',
      reference: 'manual-final.docx',
      status: 'processing',
      metadata: { continua_de: 21 },
    };
    expect(oQuePrecisaDeVoce({ fontes: [manual, resto], problemas })).toEqual(
      []
    );
  });
});

describe('a gaveta conta como a página', () => {
  // O jsdom não abre <dialog>: o "Já contei" abre a confirmação.
  beforeAll(() => {
    HTMLDialogElement.prototype.showModal = vi.fn(function abrir() {
      this.setAttribute('open', '');
    });
    HTMLDialogElement.prototype.close = vi.fn(function fechar() {
      this.removeAttribute('open');
    });
  });

  beforeEach(() => {
    store.dispatch.mockReset();
    store.dispatch.mockResolvedValue({});
    store.state = reactive({
      'autonomiaSources/getUIFlags': { fetchingList: false },
    });
  });

  afterEach(() => {
    document.body.innerHTML = '';
  });

  const montar = (props = {}) => {
    const { fontes, problemas } = cenarioPrecisaDeVoce(Date.now());
    return mount(GavetaOQueSabe, {
      attachTo: document.body,
      props: comFila({
        agente: { id: 7, name: 'Bia' },
        nome: 'Bia',
        podeGerenciar: true,
        podeContar: true,
        fase2: true,
        fontes,
        conferencias: { problemas: ref(problemas), lido: ref(true) },
        ...props,
      }),
    });
  };

  it('walks the same queue the page counts ("1 de N" with the same N)', () => {
    const wrapper = montar();
    const { esperados } = cenarioPrecisaDeVoce(Date.now());
    const cartao = wrapper.findComponent(UmProblemaPorVez);
    expect(ids(cartao.props('problemas'))).toEqual(esperados);
    expect(document.querySelector('[data-contagem]').textContent.trim()).toBe(
      'AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.CONTAGEM'
    );
    wrapper.unmount();
  });

  // Sem as conferências, a leitura ruim não tem o cartão do servidor: vira o cartão do material, com o passo da linha.
  it('shows the queue also without the checks (quote agent)', () => {
    const wrapper = montar({ conferencias: null });
    expect(
      ids(wrapper.findComponent(UmProblemaPorVez).props('problemas'))
    ).toEqual(['site-caiu-5', 'material-1', 'material-2', 'material-9']);
    wrapper.unmount();
  });

  // #3675 — quem só vê não ganha cartões que mandam agir sem botão: uma linha diz quem resolve.
  it('who only sees gets no queue, only who solves it', () => {
    const wrapper = montar({ podeGerenciar: false });
    const { esperados } = cenarioPrecisaDeVoce(Date.now());
    expect(wrapper.findComponent(UmProblemaPorVez).exists()).toBe(false);
    expect(document.querySelector('[data-quem-cuida]').textContent.trim()).toBe(
      'AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.QUEM_CUIDA'
    );
    expect(esperados.length).toBeGreaterThan(0);
    expect(document.querySelector('[data-passo-no-cartao]')).toBeNull();
    wrapper.unmount();
  });

  // #3675 — o cartão passa para o próximo depois de "Ler de novo": antes, um aviso diz o que aconteceu.
  it('says what "Ler de novo" did before the card moves on', async () => {
    const wrapper = montar({ podeContar: false, conferencias: null });
    document.querySelector('[data-um-problema] [data-acao="ler"]').click();
    await flushPromises();
    expect(store.dispatch).toHaveBeenCalledWith(
      'autonomiaSources/resync',
      expect.objectContaining({ sourceId: 5 })
    );
    const aviso = document.querySelector('[data-aviso-do-cartao]');
    expect(aviso.getAttribute('role')).toBe('status');
    expect(aviso.textContent.trim()).toBe(
      'AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.AVISO.LER'
    );
    expect(document.activeElement).toBe(aviso);
    wrapper.unmount();
  });

  it('says what the file sent from the card did', async () => {
    const wrapper = montar({ conferencias: null });
    // O primeiro cartão é o site que não abriu de novo; o próximo é o PDF ilegível, que pede outro arquivo.
    document.querySelector('[data-pular]').click();
    await flushPromises();
    document.querySelector('[data-um-problema] [data-acao="arquivo"]').click();
    const seletor = document.querySelector('[data-seletor]');
    Object.defineProperty(seletor, 'files', {
      value: [new File(['x'], 'tabela.pdf', { type: 'application/pdf' })],
      configurable: true,
    });
    seletor.dispatchEvent(new Event('change'));
    await flushPromises();
    expect(
      document.querySelector('[data-aviso-do-cartao]').textContent.trim()
    ).toBe('AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.AVISO.ARQUIVO_NO_LUGAR');
    wrapper.unmount();
  });

  // #3675 — "Já contei": o diálogo diz que nada se perde, e um aviso confirma depois de tirar.
  it('"Já contei" confirms that nothing is lost and says what it did', async () => {
    const wrapper = montar({ conferencias: null });
    document.querySelector('[data-pular]').click();
    await flushPromises();
    document.querySelector('[data-pular]').click();
    await flushPromises();
    document
      .querySelector('[data-um-problema] [data-acao="ja_contei"]')
      .click();
    await flushPromises();
    const dialogo = wrapper.findAllComponents({ name: 'DialogoAcao' })[0];
    expect(dialogo.props('texto')).toBe(
      'AGENTS.JORNADA.PAGINA.SABE.TIRAR_TEXTO_JA_CONTEI'
    );
    expect(dialogo.props('variante')).toBe('primario');
    await dialogo.props('executar')();
    await flushPromises();
    expect(store.dispatch).toHaveBeenCalledWith(
      'autonomiaSources/remove',
      expect.objectContaining({ sourceId: 2 })
    );
    expect(
      document.querySelector('[data-aviso-do-cartao]').textContent.trim()
    ).toBe('AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.AVISO.TIRADO');
    wrapper.unmount();
  });

  // #3675 — pedido "Ler de novo", a gaveta diz à página o que está sendo lido (a página tira da fila).
  it('tells the page what is being read again', async () => {
    const wrapper = montar({ podeContar: false, conferencias: null });
    document.querySelector('[data-um-problema] [data-acao="ler"]').click();
    await flushPromises();
    expect(wrapper.emitted('relendo').at(-1)).toEqual([[5]]);
    wrapper.unmount();
    expect(wrapper.emitted('relendo').at(-1)).toEqual([[]]);
  });

  // #3675 — um cartão de outro passo (páginas de fora) não esconde as saídas da página que não abriu.
  it('a card about another step keeps the line whole', async () => {
    const site = {
      id: 21,
      source_type: 'link',
      reference: 'https://loja.com.br',
      status: 'ready',
      metadata: {
        site: {
          lidas: [{ titulo: 'Loja', url: 'https://loja.com.br' }],
          caiu: [{ titulo: 'Preços', url: 'https://loja.com.br/precos' }],
          desistiu: true,
        },
      },
    };
    const problemas = [
      { id: 'paginas-21', tipo: 'paginas_de_fora', fontes: [21], total: 9 },
    ];
    const wrapper = mount(GavetaOQueSabe, {
      attachTo: document.body,
      props: comFila({
        agente: { id: 7, name: 'Bia' },
        nome: 'Bia',
        podeGerenciar: true,
        podeContar: true,
        fase2: true,
        fontes: [site],
        conferencias: { problemas: ref(problemas), lido: ref(true) },
      }),
    });
    await flushPromises();
    expect(document.querySelector('[data-acoes-do-caiu]')).toBeNull();
    document.querySelector('[data-pular]').click();
    await flushPromises();
    expect(document.querySelector('[data-no-cartao]')).toBeNull();
    expect(document.querySelector('[data-acoes-do-caiu]')).not.toBeNull();
    wrapper.unmount();
  });

  // #3675 — a linha do material do cartão não repete o texto e os botões; as outras seguem inteiras.
  it('the line of the material on the card points to the card', async () => {
    const wrapper = montar({ conferencias: null });
    await flushPromises();
    const noCartao = document.querySelectorAll('[data-no-cartao]');
    expect(noCartao).toHaveLength(1);
    expect(noCartao[0].querySelector('[data-acoes-do-caiu]')).toBeNull();
    expect(noCartao[0].querySelector('[data-passo-no-cartao]')).not.toBeNull();
    // Pulado o cartão, a linha volta inteira e a do próximo aponta para o cartão.
    document.querySelector('[data-pular]').click();
    await flushPromises();
    const [proxima] = document.querySelectorAll('[data-no-cartao]');
    expect(proxima.querySelector('[data-problema]')).toBeNull();
    expect(document.querySelectorAll('[data-acoes-do-caiu]')).toHaveLength(1);
    wrapper.unmount();
  });

  it('has no queue for the material we take care of (hired agent)', () => {
    const wrapper = montar({ somenteLeitura: true, podeGerenciar: false });
    expect(wrapper.findComponent(UmProblemaPorVez).exists()).toBe(false);
    wrapper.unmount();
  });
});

describe('o cartão do material que só a linha mostrava', () => {
  const M = 'AGENTS.JORNADA.PAGINA.SABE.MOTIVO';
  const cartao = (fonte, props = {}) =>
    mount(UmProblemaPorVez, {
      props: {
        problemas: [
          {
            id: `material-${fonte.id}`,
            tipo: 'material',
            fontes: [fonte.id],
            fonte,
          },
        ],
        nome: 'Bia',
        podeGerenciar: true,
        podeContar: true,
        ...props,
      },
    });

  it('the site that does not let us read: names it, says why and gives the steps of the line', async () => {
    const { fontes } = cenarioPrecisaDeVoce(AGORA);
    const wrapper = cartao(fontes.find(fonte => fonte.id === 2));
    // #3675 — o nome sem https://.
    expect(wrapper.get('[data-material]').text()).toBe('site2.com.br');
    expect(wrapper.get('[data-titulo]').text()).toBe(
      `${M}.SITE_FECHADO.TITULO`
    );
    expect(wrapper.get('[data-texto]').text()).toBe(`${M}.SITE_FECHADO.TEXTO`);
    expect(
      wrapper
        .findAll('[data-acoes] button')
        .map(botao => botao.attributes('data-acao'))
    ).toEqual(['contar', 'arquivo', 'ja_contei']);
    await wrapper.get('[data-acao="contar"]').trigger('click');
    await wrapper.get('[data-acao="arquivo"]').trigger('click');
    expect(wrapper.emitted('corrigir')).toHaveLength(1);
    expect(wrapper.emitted('mandarOutro')).toEqual([[2]]);
    // #3675 — depois de contar, "Já contei, pode tirar este site" (a gaveta confirma antes de tirar).
    await wrapper.get('[data-acao="ja_contei"]').trigger('click');
    expect(wrapper.emitted('jaContei')).toEqual([[2]]);
    wrapper.unmount();
  });

  it('the address that does not exist leads to fixing it', async () => {
    const wrapper = cartao({
      id: 20,
      source_type: 'link',
      reference: 'https://loja.com.br/precoz',
      status: 'failed',
      motivo: 'site_nao_existe',
    });
    expect(wrapper.get('[data-material]').text()).toBe(
      'https://loja.com.br/precoz'
    );
    await wrapper.get('[data-acao="endereco"]').trigger('click');
    expect(wrapper.emitted('corrigirEndereco')).toEqual([[20]]);
    wrapper.unmount();
  });

  it('without a known reason, the text of the line and the two ways out it names', async () => {
    const fonte = {
      id: 21,
      source_type: 'file',
      reference: 'antigo.pdf',
      status: 'failed',
    };
    const wrapper = cartao(fonte);
    expect(wrapper.get('[data-titulo]').text()).toBe(
      'AGENTS.JORNADA.PAGINA.SABE.FALHA_ARQUIVO'
    );
    expect(
      wrapper
        .findAll('[data-acoes] button')
        .map(botao => botao.attributes('data-acao'))
    ).toEqual(['arquivo', 'contar']);
    await wrapper.get('[data-acao="arquivo"]').trigger('click');
    expect(wrapper.emitted('mandarOutro')).toEqual([[21]]);
    wrapper.unmount();
    // Sem a conversa, só o arquivo.
    const semConversa = cartao(fonte, { podeContar: false });
    expect(
      semConversa
        .findAll('[data-acoes] button')
        .map(botao => botao.attributes('data-acao'))
    ).toEqual(['arquivo']);
    semConversa.unmount();
  });

  // Codex — no agente de cotação não há conversa: "Contar na conversa" não levaria a lugar nenhum.
  it('the site page that did not open again, without the conversation: read again or send a file', async () => {
    const { fontes } = cenarioPrecisaDeVoce(AGORA);
    const [caiu] = oQuePrecisaDeVoce({ fontes, agora: AGORA });
    const wrapper = mount(UmProblemaPorVez, {
      props: { problemas: [caiu], nome: 'Bia', podeGerenciar: true },
    });
    expect(wrapper.get('[data-texto]').text()).toBe(
      'AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.SITE_CAIU.TEXTO_SEM_CONVERSA'
    );
    expect(
      wrapper
        .findAll('[data-acoes] button')
        .map(botao => botao.attributes('data-acao'))
    ).toEqual(['ler', 'mandar-novo']);
    await wrapper.get('[data-acao="ler"]').trigger('click');
    await wrapper.get('[data-acao="mandar-novo"]').trigger('click');
    expect(wrapper.emitted('lerDeNovo')).toEqual([[5, 'site-caiu-5']]);
    expect(wrapper.emitted('mandarNovo')).toHaveLength(1);
    expect(wrapper.emitted('corrigir')).toBeUndefined();
    wrapper.unmount();
  });

  it('who only sees reads the card, without the actions', () => {
    const { fontes } = cenarioPrecisaDeVoce(AGORA);
    const wrapper = cartao(
      fontes.find(fonte => fonte.id === 2),
      {
        podeGerenciar: false,
      }
    );
    expect(wrapper.find('[data-acoes]').exists()).toBe(false);
    wrapper.unmount();
  });
});
