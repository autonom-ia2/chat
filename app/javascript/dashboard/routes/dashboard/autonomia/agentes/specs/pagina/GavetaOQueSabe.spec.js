import { nextTick, reactive, ref } from 'vue';
import { mount, flushPromises } from '@vue/test-utils';
import GavetaOQueSabe from '../../components/pagina/GavetaOQueSabe.vue';
import { MAX_ARQUIVO, MAX_FONTES, MAX_FOTO } from '../../utils/pagina';
import { comFila } from './filaDaPagina';

// T09 · O que sabe: arquivos e sites em palavras (sem nota nem %), mandar arquivo (até 25 ou 50 MB, conforme o formato) ou site,
// ler de novo, tirar com confirmação, erro padrão e as perguntas de clientes (FAQ que já existe).
const store = vi.hoisted(() => ({ dispatch: vi.fn(), state: null }));
vi.mock('dashboard/composables/store', async () => {
  const { computed } = await import('vue');
  return {
    useStore: () => store,
    useMapGetter: nome => computed(() => store.state?.[nome] ?? false),
  };
});
const alerta = vi.hoisted(() => vi.fn());
vi.mock('dashboard/composables', () => ({ useAlert: alerta }));
const faq = vi.hoisted(() => ({ approve: vi.fn(), ignore: vi.fn() }));
vi.mock('dashboard/api/autonomia/faqSuggestions', () => ({ default: faq }));

const no = seletor => document.querySelector(seletor);
const todos = seletor => [...document.querySelectorAll(seletor)];
const clicar = async seletor => {
  no(seletor).click();
  await flushPromises();
};

const fonte = (id, extra = {}) => ({
  id,
  source_type: 'pdf',
  reference: `arquivo-${id}.pdf`,
  status: 'ready',
  review: { status: 'accepted', quality_score: 87, confidence: 0.9 },
  ...extra,
});

const preparar = (fontes = []) => {
  store.state = reactive({
    'autonomiaSources/getKnowledgeSources': fontes,
    'autonomiaSources/getUIFlags': { fetchingList: false },
  });
};

const montar = props =>
  mount(GavetaOQueSabe, {
    attachTo: document.body,
    props: comFila({
      agente: { id: 7, name: 'Bia' },
      nome: 'Bia',
      podeGerenciar: true,
      fontes: store.state['autonomiaSources/getKnowledgeSources'],
      ...props,
    }),
  });

const escolherArquivo = arquivo => {
  const seletor = no('[data-seletor]');
  Object.defineProperty(seletor, 'files', {
    value: [arquivo],
    configurable: true,
  });
  seletor.dispatchEvent(new Event('change'));
};

describe('GavetaOQueSabe', () => {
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
    alerta.mockReset();
    preparar();
  });

  afterEach(() => {
    document.body.innerHTML = '';
  });

  it('shows each file in words, never a score', async () => {
    preparar([
      fonte(1),
      fonte(2, { status: 'processing', review: null }),
      fonte(3, { status: 'failed' }),
      fonte(4, {
        source_type: 'link',
        reference: 'loja.com',
        review: { status: 'needs_resend' },
      }),
    ]);
    const wrapper = montar();
    await nextTick();

    expect(todos('[data-fonte]').map(f => f.dataset.estado)).toEqual([
      'pronto',
      'lendo',
      'falha',
      'falha',
    ]);
    const texto = document.body.textContent;
    expect(texto).toContain('SABE.FALHA_ARQUIVO');
    expect(texto).toContain('SABE.FALHA_SITE');
    expect(texto).not.toContain('%');
    expect(texto).not.toContain('87');
    expect(texto).not.toContain('0.9');
    wrapper.unmount();
  });

  // #1426 — na Fase 2, "Pronto" só depois de a revisão aprovar: Lendo → Revisando → Pronto ou Precisa de você.
  describe('real state of the material (Fase 2)', () => {
    const REVISADO = '2026-10-19T12:00:00Z';

    it('shows reading, reviewing, ready and needs-you in words', async () => {
      preparar([
        fonte(1, { status: 'processing', review: { status: 'needs_review' } }),
        fonte(2, { review: { status: 'needs_review', reviewed_at: null } }),
        fonte(3, { review: { status: 'accepted', reviewed_at: REVISADO } }),
        fonte(4, { review: { status: 'needs_resend', reviewed_at: REVISADO } }),
        fonte(5, { status: 'failed' }),
      ]);
      const wrapper = montar({ fase2: true });
      await nextTick();

      expect(todos('[data-fonte]').map(f => f.dataset.estado)).toEqual([
        'lendo',
        'revisando',
        'pronto',
        'atencao',
        'falha',
      ]);
      const textos = todos('[data-estado-texto]').map(e => e.textContent);
      expect(textos[1]).toContain('SABE.REVISANDO');
      expect(textos[1]).not.toContain('SABE.PRONTO');
      expect(textos[3]).toContain('SABE.ATENCAO');
      wrapper.unmount();
    });

    it('shows the short reason of a material sent back and offers to send another', async () => {
      preparar([
        fonte(4, {
          review: {
            status: 'needs_resend',
            reviewed_at: REVISADO,
            reason: 'A foto saiu cortada.',
          },
        }),
        fonte(5, { review: { status: 'needs_resend', reviewed_at: REVISADO } }),
      ]);
      const wrapper = montar({ fase2: true });
      await nextTick();

      // #3675 — o primeiro está no cartão: o motivo e o botão ficam lá, e a linha dele aponta para o cartão.
      expect(no('[data-um-problema] [data-texto]').textContent).toContain(
        'A foto saiu cortada.'
      );
      const [primeira, segunda] = todos('[data-fonte]');
      expect(primeira.querySelector('[data-problema]')).toBeNull();
      expect(primeira.querySelector('[data-passo-no-cartao]')).not.toBeNull();
      expect(segunda.querySelector('[data-problema]').textContent).toContain(
        'SABE.ATENCAO_TEXTO'
      );
      expect(todos('[data-fonte] [data-mandar-outro]')).toHaveLength(1);
      expect(primeira.textContent).not.toContain('SABE.FALHA_TEXTO');
      wrapper.unmount();
    });

    it('sends an image as a photo (read and reviewed) only with Fase 2', async () => {
      const imagem = { name: 'tabela.jpg', type: 'image/jpeg', size: 10 };
      let wrapper = montar({ fase2: true });
      await clicar('[data-mandar]');
      escolherArquivo(imagem);
      await flushPromises();
      expect(store.dispatch).toHaveBeenCalledWith('autonomiaSources/create', {
        agentId: 7,
        descriptor: { file: imagem, kind: 'knowledge', sourceType: 'foto' },
      });
      wrapper.unmount();
      document.body.innerHTML = '';

      store.dispatch.mockClear();
      wrapper = montar();
      await clicar('[data-mandar]');
      escolherArquivo(imagem);
      await flushPromises();
      expect(store.dispatch).toHaveBeenCalledWith('autonomiaSources/create', {
        agentId: 7,
        descriptor: { file: imagem, kind: 'knowledge' },
      });
      wrapper.unmount();
    });

    // R4 — foto acima de 5 MB nem sai; recusa do servidor mostra a mensagem dele, sem "Tentar de novo".
    it('stops a photo above 5 MB before sending it', async () => {
      const wrapper = montar({ fase2: true });
      await clicar('[data-mandar]');
      escolherArquivo({
        name: 'tabela.jpg',
        type: 'image/jpeg',
        size: MAX_FOTO + 1,
      });
      await flushPromises();

      expect(no('[data-erro-arquivo]').textContent).toContain(
        'SABE.FOTO_GRANDE'
      );
      expect(store.dispatch).not.toHaveBeenCalled();
      wrapper.unmount();
    });

    it('shows the message of a refusal by the server and does not offer to try again', async () => {
      const recusa = new Error('Este arquivo não é uma foto.');
      recusa.status = 422;
      store.dispatch.mockRejectedValueOnce(recusa);
      const wrapper = montar({ fase2: true });
      await clicar('[data-mandar]');
      escolherArquivo({ name: 'tabela.png', type: 'image/png', size: 10 });
      await flushPromises();

      expect(no('[data-erro-arquivo]').textContent).toContain(
        'Este arquivo não é uma foto.'
      );
      expect(no('[data-erro-salvar]')).toBeNull();
      wrapper.unmount();
    });

    it('lets a file stuck in review be read again after the polling gave up', async () => {
      const recente = new Date().toISOString();
      const antigo = new Date(Date.now() - 3600 * 1000).toISOString();
      preparar([
        fonte(2, {
          updated_at: antigo,
          review: { status: 'needs_review', reviewed_at: null },
        }),
        fonte(3, {
          updated_at: recente,
          review: { status: 'needs_review', reviewed_at: null },
        }),
      ]);
      const wrapper = montar({ fase2: true });
      await nextTick();
      const menus = todos('[data-fonte] [aria-haspopup="menu"]');

      menus[0].click();
      await nextTick();
      expect(todos('[role="menuitem"]').map(i => i.textContent.trim())).toEqual(
        [
          'AGENTS.JORNADA.PAGINA.SABE.LER_DE_NOVO',
          'AGENTS.JORNADA.PAGINA.SABE.TIRAR',
        ]
      );
      todos('[role="menuitem"]')[0].click();
      await flushPromises();
      expect(store.dispatch).toHaveBeenCalledWith('autonomiaSources/resync', {
        agentId: 7,
        sourceId: 2,
      });

      menus[1].click();
      await nextTick();
      expect(todos('[role="menuitem"]').map(i => i.textContent.trim())).toEqual(
        ['AGENTS.JORNADA.PAGINA.SABE.TIRAR']
      );
      wrapper.unmount();
    });

    // S4 — também o "Lendo…" parado além do teto, para arquivo e foto; o que acabou de começar, não; fora da Fase 2, não.
    it('lets a file or photo stuck in reading be read again, only in the Fase 2', async () => {
      const antigo = new Date(Date.now() - 3600 * 1000).toISOString();
      const recente = new Date().toISOString();
      const lendo = { status: 'processing', review: null };
      preparar([
        fonte(2, { ...lendo, updated_at: antigo }),
        fonte(3, {
          ...lendo,
          updated_at: antigo,
          source_type: 'foto',
          reference: 'tabela.jpg',
        }),
        fonte(4, { ...lendo, updated_at: recente }),
      ]);
      const LER = 'AGENTS.JORNADA.PAGINA.SABE.LER_DE_NOVO';
      const opcoes = async indice => {
        const wrapper = montar({ fase2: indice !== 'fora' });
        await nextTick();
        todos('[data-fonte] [aria-haspopup="menu"]')[
          indice === 'fora' ? 0 : indice
        ].click();
        await nextTick();
        const textos = todos('[role="menuitem"]').map(i =>
          i.textContent.trim()
        );
        wrapper.unmount();
        return textos;
      };

      expect(await opcoes(0)).toContain(LER);
      expect(await opcoes(1)).toContain(LER);
      expect(await opcoes(2)).toEqual(['AGENTS.JORNADA.PAGINA.SABE.TIRAR']);
      expect(await opcoes('fora')).toEqual([
        'AGENTS.JORNADA.PAGINA.SABE.TIRAR',
      ]);
    });

    it('says it is reading the text of the photo of the creation', async () => {
      preparar([
        fonte(6, {
          source_type: 'foto',
          reference: 'tabela.jpg',
          status: 'processing',
          review: null,
        }),
      ]);
      const wrapper = montar({ fase2: true });
      await nextTick();

      expect(no('[data-estado-texto]').textContent).toContain(
        'SABE.LENDO_FOTO'
      );
      expect(no('[data-fonte] .i-lucide-image')).not.toBeNull();
      wrapper.unmount();
    });

    it('keeps today states without the Fase 2', async () => {
      preparar([
        fonte(2, { review: { status: 'needs_review', reviewed_at: null } }),
      ]);
      const wrapper = montar();
      await nextTick();

      expect(no('[data-fonte]').dataset.estado).toBe('pronto');
      wrapper.unmount();
    });
  });

  it('says it knows only the conversation when there are no files', async () => {
    const wrapper = montar();
    await nextTick();
    expect(no('[data-vazio]').textContent).toContain('SABE.VAZIO');
    wrapper.unmount();
  });

  it('sends a file as knowledge and refuses one above 25 MB', async () => {
    const wrapper = montar();
    await clicar('[data-mandar]');
    expect(no('[data-adicionar]')).not.toBeNull();

    escolherArquivo({ name: 'grande.txt', size: MAX_ARQUIVO + 1 });
    await flushPromises();
    expect(no('[data-erro-arquivo]').textContent).toContain('SABE.GRANDE_ATE');
    expect(store.dispatch).not.toHaveBeenCalled();

    // #3540 — Word, PowerPoint, planilha e PDF vão até 50 MB; o servidor confere de novo.
    const word = { name: 'manual.DOCX', size: MAX_ARQUIVO + 1 };
    escolherArquivo(word);
    await flushPromises();
    expect(store.dispatch).toHaveBeenCalledWith('autonomiaSources/create', {
      agentId: 7,
      descriptor: { file: word, kind: 'knowledge' },
    });
    store.dispatch.mockClear();

    const arquivo = { name: 'precos.pdf', size: 10 };
    escolherArquivo(arquivo);
    await flushPromises();
    expect(store.dispatch).toHaveBeenCalledWith('autonomiaSources/create', {
      agentId: 7,
      descriptor: { file: arquivo, kind: 'knowledge' },
    });
    expect(no('[data-adicionar]')).toBeNull();
    wrapper.unmount();
  });

  it('checks the website address before sending it', async () => {
    const wrapper = montar();
    await clicar('[data-mandar]');
    const campo = no('[data-site]');
    campo.value = 'minha loja';
    campo.dispatchEvent(new Event('input'));
    await clicar('[data-mandar-site]');
    expect(no('[data-erro-site]').textContent).toContain('SABE.SITE_ERRO');
    expect(campo.getAttribute('aria-invalid')).toBe('true');
    expect(store.dispatch).not.toHaveBeenCalled();

    campo.value = 'www.sualoja.com.br';
    campo.dispatchEvent(new Event('input'));
    await clicar('[data-mandar-site]');
    expect(store.dispatch).toHaveBeenCalledWith('autonomiaSources/create', {
      agentId: 7,
      descriptor: { url: 'https://www.sualoja.com.br/', kind: 'knowledge' },
    });
    wrapper.unmount();
  });

  it('shows the standard error and retries the same save', async () => {
    store.dispatch.mockRejectedValueOnce(new Error('500'));
    const wrapper = montar();
    await clicar('[data-mandar]');
    escolherArquivo({ name: 'a.pdf', size: 10 });
    await flushPromises();
    expect(no('[data-erro-salvar]').textContent).toContain(
      'SABE.ERRO_GARANTIA'
    );

    await clicar('[data-erro-salvar] button');
    expect(store.dispatch).toHaveBeenCalledTimes(2);
    expect(no('[data-erro-salvar]')).toBeNull();
    wrapper.unmount();
  });

  it('replaces a file it could not read: sends the new one, then removes the old', async () => {
    preparar([fonte(3, { status: 'failed' })]);
    const wrapper = montar();
    await clicar('[data-mandar-outro]');
    const arquivo = { name: 'novo.pdf', size: 10 };
    escolherArquivo(arquivo);
    await flushPromises();
    expect(store.dispatch.mock.calls.map(chamada => chamada[0])).toEqual([
      'autonomiaSources/create',
      'autonomiaSources/remove',
    ]);
    expect(store.dispatch.mock.calls[1][1]).toEqual({
      agentId: 7,
      sourceId: 3,
    });
    wrapper.unmount();
  });

  it('retries only the removal when the new file went in but the old one stayed', async () => {
    preparar([fonte(3, { status: 'failed' })]);
    store.dispatch.mockImplementation(async acao => {
      if (acao === 'autonomiaSources/remove') throw new Error('500');
      return {};
    });
    const wrapper = montar();
    await clicar('[data-mandar-outro]');
    escolherArquivo({ name: 'novo.pdf', size: 10 });
    await flushPromises();
    expect(no('[data-erro-salvar]')).not.toBeNull();

    store.dispatch.mockReset();
    store.dispatch.mockResolvedValue({});
    await clicar('[data-erro-salvar] button');
    expect(store.dispatch.mock.calls.map(chamada => chamada[0])).toEqual([
      'autonomiaSources/remove',
    ]);
    expect(no('[data-erro-salvar]')).toBeNull();
    wrapper.unmount();
  });

  it('keeps the list on screen while it is read again, and shows loading only the first time', async () => {
    const lista = [fonte(1), fonte(2)];
    const wrapper = montar({ fontes: lista });
    expect(todos('[data-fonte]')).toHaveLength(2);
    await wrapper.setProps({ fontes: [], carregandoFontes: true });
    expect(todos('[data-fonte]')).toHaveLength(0);
    expect(no('[data-vazio]')).toBeNull();
    wrapper.unmount();
  });

  it('reads a website again and removes a file after confirming', async () => {
    preparar([
      fonte(4, { source_type: 'link', reference: 'loja.com' }),
      fonte(5),
    ]);
    const wrapper = montar();
    await nextTick();
    const menus = todos('[data-fonte] [aria-haspopup="menu"]');

    menus[0].click();
    await nextTick();
    expect(todos('[role="menuitem"]').map(i => i.textContent.trim())).toEqual([
      'AGENTS.JORNADA.PAGINA.SABE.LER_DE_NOVO',
      'AGENTS.JORNADA.PAGINA.SABE.TIRAR',
    ]);
    todos('[role="menuitem"]')[0].click();
    await flushPromises();
    expect(store.dispatch).toHaveBeenCalledWith('autonomiaSources/resync', {
      agentId: 7,
      sourceId: 4,
    });

    menus[1].click();
    await nextTick();
    expect(todos('[role="menuitem"]')).toHaveLength(1);
    todos('[role="menuitem"]')[0].click();
    await nextTick();
    await clicar('[data-confirmar]');
    expect(store.dispatch).toHaveBeenLastCalledWith('autonomiaSources/remove', {
      agentId: 7,
      sourceId: 5,
    });
    wrapper.unmount();
  });

  describe('Ler de novo (#1369)', () => {
    const SITE = fonte(4, {
      source_type: 'link',
      reference: 'loja.com',
      synced_at: '2026-10-12T10:00:00Z',
    });
    const estadoDaLinha = () => no('[data-fonte]').dataset.estado;
    const pedirLerDeNovo = async () => {
      no('[data-fonte] [aria-haspopup="menu"]').click();
      await nextTick();
      todos('[role="menuitem"]')[0].click();
      await vi.advanceTimersByTimeAsync(0);
    };

    beforeEach(() => vi.useFakeTimers());
    afterEach(() => vi.useRealTimers());

    it('shows "Lendo…", announced, until the website is read again', async () => {
      const wrapper = montar({ fontes: [SITE] });
      expect(estadoDaLinha()).toBe('pronto');
      await pedirLerDeNovo();

      // A API devolveu o site como estava ("ready"): a linha diz que está lendo.
      expect(estadoDaLinha()).toBe('lendo');
      const status = no('[data-estado-texto]');
      expect(status.getAttribute('role')).toBe('status');
      expect(status.getAttribute('aria-live')).toBe('polite');
      expect(status.textContent).toContain('AGENTS.JORNADA.PAGINA.SABE.LENDO');
      expect(
        no('[data-fonte] [aria-haspopup="menu"]').parentElement.getAttribute(
          'aria-busy'
        )
      ).toBe('true');

      // O servidor ainda não começou: a página relê a lista a cada 4 s.
      await vi.advanceTimersByTimeAsync(4000);
      expect(wrapper.emitted('reler')).toHaveLength(1);
      await wrapper.setProps({ fontes: [{ ...SITE }] });
      expect(estadoDaLinha()).toBe('lendo');

      // Leu de novo (synced_at mudou): volta "Pronto" e as releituras param.
      await wrapper.setProps({
        fontes: [{ ...SITE, synced_at: '2026-10-12T10:05:00Z' }],
      });
      expect(estadoDaLinha()).toBe('pronto');
      expect(
        no('[data-fonte] [aria-haspopup="menu"]').parentElement.hasAttribute(
          'aria-busy'
        )
      ).toBe(false);
      await vi.advanceTimersByTimeAsync(20000);
      expect(wrapper.emitted('reler')).toHaveLength(1);
      wrapper.unmount();
    });

    it('shows "Lendo…" for a website it could not read, until the new reading ends', async () => {
      const falho = { ...SITE, status: 'failed' };
      const wrapper = montar({ fontes: [falho] });
      expect(estadoDaLinha()).toBe('falha');
      await pedirLerDeNovo();

      // A API devolveu o site ainda "failed": não é a resposta da nova leitura.
      expect(estadoDaLinha()).toBe('lendo');
      await wrapper.setProps({ fontes: [{ ...falho }] });
      expect(estadoDaLinha()).toBe('lendo');

      // O servidor começou a ler e terminou de novo sem conseguir: aí sim, falhou.
      await wrapper.setProps({ fontes: [{ ...falho, status: 'processing' }] });
      expect(estadoDaLinha()).toBe('lendo');
      await wrapper.setProps({ fontes: [{ ...falho }] });
      expect(estadoDaLinha()).toBe('falha');
      wrapper.unmount();
    });

    it('skips a re-read tick while the previous reading is still on its way', async () => {
      const wrapper = montar({ fontes: [SITE] });
      await pedirLerDeNovo();

      store.state['autonomiaSources/getUIFlags'] = { fetchingList: true };
      await vi.advanceTimersByTimeAsync(8000);
      expect(wrapper.emitted('reler')).toBeUndefined();
      expect(estadoDaLinha()).toBe('lendo');

      store.state['autonomiaSources/getUIFlags'] = { fetchingList: false };
      await vi.advanceTimersByTimeAsync(4000);
      expect(wrapper.emitted('reler')).toHaveLength(1);
      wrapper.unmount();
    });

    it('stops after 60 s without the server starting, keeping the current state', async () => {
      const wrapper = montar({ fontes: [SITE] });
      await pedirLerDeNovo();
      expect(estadoDaLinha()).toBe('lendo');

      await vi.advanceTimersByTimeAsync(60000);
      expect(estadoDaLinha()).toBe('pronto');
      const releituras = wrapper.emitted('reler').length;
      expect(releituras).toBe(15);

      await vi.advanceTimersByTimeAsync(60000);
      expect(wrapper.emitted('reler')).toHaveLength(releituras);
      wrapper.unmount();
    });
  });

  it('is read-only for view-only seats', async () => {
    preparar([fonte(3, { status: 'failed' })]);
    const wrapper = montar({ podeGerenciar: false, perguntas: [{ id: 1 }] });
    await nextTick();
    expect(no('[data-mandar]')).toBeNull();
    expect(no('[data-mandar-outro]')).toBeNull();
    expect(no('[data-fonte] [aria-haspopup="menu"]')).toBeNull();
    expect(no('[data-perguntas]')).toBeNull();
    wrapper.unmount();
  });

  // #3211 — o agente contratado: a base é a oficial da seguradora, mantida pela Autonom.ia. Quem gerencia lê a lista,
  // sem mandar, tirar, ler de novo nem conferir perguntas (a API recusa; a tela não oferece).
  it('lists the base without any writing button when it is read-only', async () => {
    preparar([fonte(3, { status: 'failed' }), fonte(4)]);
    const wrapper = montar({ somenteLeitura: true, perguntas: [{ id: 1 }] });
    await nextTick();
    expect(todos('[data-fonte]')).toHaveLength(2);
    expect(no('[data-mandar]')).toBeNull();
    expect(no('[data-adicionar]')).toBeNull();
    expect(no('[data-mandar-outro]')).toBeNull();
    expect(no('[data-fonte] [aria-haspopup="menu"]')).toBeNull();
    expect(no('[data-perguntas]')).toBeNull();
    wrapper.unmount();
  });

  // #3505: no contratado, a gaveta diz quem cuida do material e onde a corretora conta o que é dela.
  it('says the hired agent material is official and where to write the brokerage notes', async () => {
    preparar([fonte(4)]);
    const contratado = montar({
      somenteLeitura: true,
      agente: {
        id: 7,
        name: 'Bia',
        contratado: { modelo: 'seguro_auto_justos' },
      },
    });
    await nextTick();
    expect(no('[data-sabe-oficial]').textContent).toContain(
      'JUSTOS.PAGINA.SABE_OFICIAL'
    );
    contratado.unmount();

    const comum = montar({});
    await nextTick();
    expect(no('[data-sabe-oficial]')).toBeNull();
    comum.unmount();
  });

  it('shows the read error with a retry', async () => {
    const wrapper = montar({ erroLer: true });
    await clicar('[data-erro-ler] button');
    expect(wrapper.emitted('reler')).toHaveLength(1);
    wrapper.unmount();
  });

  describe('perguntas dos clientes', () => {
    const PERGUNTAS = [
      { id: 11, question: 'Tem estacionamento?', answer: 'Sim, gratuito.' },
      { id: 12, question: 'Aceita Pix?', answer: 'Aceitamos.' },
    ];

    it('teaches one as it is', async () => {
      faq.approve.mockResolvedValue({});
      const wrapper = montar({ perguntas: PERGUNTAS });
      await nextTick();
      expect(todos('[data-pergunta]')).toHaveLength(2);
      await clicar('[data-ensinar]');
      expect(faq.approve).toHaveBeenCalledWith(7, 11);
      expect(alerta).toHaveBeenCalledWith('AGENTS.JORNADA.PAGINA.SABE.ENSINOU');
      expect(wrapper.emitted('perguntaResolvida')).toEqual([[11]]);
      wrapper.unmount();
    });

    it('changes and teaches, or skips for now', async () => {
      faq.approve.mockResolvedValue({});
      faq.ignore.mockResolvedValue({});
      const wrapper = montar({ perguntas: PERGUNTAS });
      await clicar('[data-mudar]');
      const [pergunta] = todos('[data-pergunta] input');
      pergunta.value = 'Tem estacionamento grátis?';
      pergunta.dispatchEvent(new Event('input'));
      await nextTick();
      no('[data-pergunta] form').dispatchEvent(new Event('submit'));
      await flushPromises();
      expect(faq.approve).toHaveBeenCalledWith(7, 11, {
        question: 'Tem estacionamento grátis?',
        answer: 'Sim, gratuito.',
      });

      todos('[data-agora-nao]')[1].click();
      await flushPromises();
      expect(faq.ignore).toHaveBeenCalledWith(7, 12);
      wrapper.unmount();
    });
  });

  // #1426 (4b) — com as conferências (Fase 2, fora da Lia): o "um problema por vez" no topo.
  describe('conferências', () => {
    const conferenciasCom = ({ problemas = [] } = {}) => ({
      problemas: ref(problemas),
      lido: ref(true),
      erro: ref(false),
      ler: vi.fn(),
      resolver: vi.fn().mockResolvedValue(),
    });
    const PRONTA = fonte(4, {
      review: { status: 'accepted', reviewed_at: '2026-10-19T12:00:00Z' },
    });
    const CONTRADICAO = {
      id: 'contradicao-a',
      tipo: 'contradicao',
      fontes: [4],
      assunto: 'sábado',
      opcoes: [{ valor: 4, onde: 'arquivo-4.pdf', diz: '13h' }],
    };
    const PAGINAS = {
      id: 'paginas-4',
      tipo: 'paginas_de_fora',
      fontes: [4],
      nome: 'arquivo-4.pdf',
      total: 40,
      lidas: 30,
      motivos: ['limite'],
    };

    it('sem conferências (fora da Fase 2 ou na Lia), a gaveta de antes', () => {
      preparar([PRONTA]);
      const wrapper = montar({ fase2: true });
      expect(no('[data-um-problema]')).toBeNull();
      wrapper.unmount();
    });

    it('mostra o cartão; a linha do material da contradição segue "Pronto" (não reprova)', () => {
      preparar([PRONTA]);
      const conferencias = conferenciasCom({ problemas: [CONTRADICAO] });
      const wrapper = montar({ fase2: true, conferencias });
      expect(no('[data-um-problema]').dataset.tipo).toBe('contradicao');
      expect(no('[data-tudo-certo]')).toBeNull();
      expect(no('[data-fonte]').dataset.estado).toBe('pronto');
      wrapper.unmount();
    });

    it('escolha recusada pelo servidor: aviso ao lado e a lista é relida', async () => {
      preparar([PRONTA]);
      const conferencias = conferenciasCom({ problemas: [CONTRADICAO] });
      conferencias.resolver.mockRejectedValue({
        response: { data: { error: 'Isto já foi resolvido.' } },
      });
      const wrapper = montar({ fase2: true, conferencias });
      todos('[role="radio"]')[0].click();
      await nextTick();
      await clicar('[data-acao="usar"]');
      expect(conferencias.resolver).toHaveBeenCalledWith('contradicao-a', 4);
      expect(no('[data-erro-conferencia]').textContent).toContain(
        'Isto já foi resolvido.'
      );
      expect(conferencias.ler).toHaveBeenCalled();
      wrapper.unmount();
    });

    // #3540 — o arquivo novo leva o lido em parte (`continuaDe`), e o cartão sai assim que ele chega.
    it('páginas de fora: "mandar o resto" acrescenta um arquivo sem tirar o lido, e a página tira o cartão', async () => {
      preparar([PRONTA]);
      const conferencias = conferenciasCom({ problemas: [PAGINAS] });
      const wrapper = montar({ fase2: true, conferencias });
      await clicar('[data-acao="mandar-resto"]');
      escolherArquivo(
        new File(['x'], 'resto.pdf', { type: 'application/pdf' })
      );
      await flushPromises();
      expect(store.dispatch).toHaveBeenCalledWith(
        'autonomiaSources/create',
        expect.objectContaining({
          agentId: 7,
          descriptor: expect.objectContaining({
            continuaDe: PAGINAS.fontes[0],
          }),
        })
      );
      // A página tira o cartão da fila (`continuou`), como no site.
      expect(wrapper.emitted('continuou')).toEqual([[PAGINAS.fontes[0]]]);
      expect(store.dispatch).not.toHaveBeenCalledWith(
        'autonomiaSources/remove',
        expect.anything()
      );
      wrapper.unmount();
    });

    // #3540 — "Já contei o que falta" pede confirmação (o cartão sai até a próxima leitura), e o aviso vem sozinho, sem o
    // "Tudo certo" ao lado.
    it('páginas de fora: "já contei" confirma antes, tira o cartão e avisa com o que Bia responde', async () => {
      preparar([PRONTA]);
      const conferencias = conferenciasCom({ problemas: [PAGINAS] });
      conferencias.resolver.mockImplementation(async () => {
        conferencias.problemas.value = [];
      });
      const wrapper = montar({ fase2: true, conferencias, podeContar: true });
      await clicar('[data-acao="ja-contei"]');
      expect(conferencias.resolver).not.toHaveBeenCalled();
      const sim = todos('[data-confirmar]').find(
        botao =>
          botao.textContent.trim() ===
          'AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.PAGINAS.CONFIRMAR'
      );
      sim.click();
      await flushPromises();
      expect(conferencias.resolver).toHaveBeenCalledWith(
        'paginas-4',
        'ja_contei'
      );
      expect(no('[data-aviso-do-cartao]').textContent.trim()).toBe(
        'AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.PAGINAS.PRONTO'
      );
      expect(no('[data-tudo-certo]')).toBeNull();
      wrapper.unmount();
    });

    it('duplicado: "ficar só com X" tira o repetido pelo Tirar, depois de confirmar', async () => {
      preparar([PRONTA, fonte(5)]);
      const conferencias = conferenciasCom({
        problemas: [
          {
            id: 'duplicado-4-5',
            tipo: 'duplicado',
            fontes: [4, 5],
            nome: 'arquivo-4.pdf',
            outro: 'arquivo-5.pdf',
            manter: 4,
            tirar: 5,
          },
        ],
      });
      const wrapper = montar({ fase2: true, conferencias });
      await clicar('[data-acao="um-so"]');
      expect(store.dispatch).not.toHaveBeenCalledWith(
        'autonomiaSources/remove',
        expect.anything()
      );
      await clicar('[data-confirmar]');
      expect(store.dispatch).toHaveBeenLastCalledWith(
        'autonomiaSources/remove',
        {
          agentId: 7,
          sourceId: 5,
        }
      );
      expect(conferencias.resolver).not.toHaveBeenCalled();
      wrapper.unmount();
    });

    it('"tudo certo" só sem problema e com todo material pronto', () => {
      preparar([PRONTA]);
      const wrapper = montar({ fase2: true, conferencias: conferenciasCom() });
      expect(no('[data-tudo-certo]')).not.toBeNull();
      wrapper.unmount();

      preparar([PRONTA, fonte(5, { status: 'processing' })]);
      const lendo = montar({ fase2: true, conferencias: conferenciasCom() });
      expect(no('[data-tudo-certo]')).toBeNull();
      lendo.unmount();
    });
  });

  // #3532 — na página do agente pronto: "Contar na conversa" abre "Mudar {nome}" (o mesmo `corrigir` do cartão) só no
  // agente que aceita mudar conversando, e "Corrigir o endereço" troca o site que não existe pelo corrigido.
  describe('com o motivo do servidor', () => {
    const quebrado = fonte(5, {
      source_type: 'link',
      reference: 'https://loja.com.br/precos',
      status: 'failed',
      motivo: 'site_nao_existe',
      review: { status: 'needs_review', reviewed_at: null },
    });
    const fechado = fonte(6, {
      source_type: 'link',
      reference: 'https://loja.com.br',
      status: 'failed',
      motivo: 'site_fechado',
    });

    it('leads to "Mudar" only on an agent that changes by conversation', async () => {
      preparar([fechado]);
      const wrapper = montar({ podeContar: true });
      await clicar('[data-acao="contar"]');
      expect(wrapper.emitted('corrigir')).toHaveLength(1);
      wrapper.unmount();

      const semConversa = montar();
      expect(no('[data-acao="contar"]')).toBeNull();
      expect(no('[data-acao="arquivo"]')).not.toBeNull();
      semConversa.unmount();
    });

    it('fixes the address: the field comes filled, the corrected site goes in and the old one goes out', async () => {
      preparar([quebrado]);
      const wrapper = montar();
      await clicar('[data-acao="endereco"]');
      const campo = no('[data-site]');
      expect(campo.value).toBe('https://loja.com.br/precos');
      campo.value = 'https://loja.com.br/tabela';
      campo.dispatchEvent(new Event('input'));
      await clicar('[data-mandar-site]');
      expect(store.dispatch.mock.calls.map(chamada => chamada[0])).toEqual([
        'autonomiaSources/create',
        'autonomiaSources/remove',
      ]);
      expect(store.dispatch.mock.calls[1][1]).toEqual({
        agentId: 7,
        sourceId: 5,
      });
      wrapper.unmount();
    });

    it('with the base full, takes the broken site out first, or the server would refuse the corrected one', async () => {
      const cheia = Array.from({ length: MAX_FONTES - 1 }, (_, i) =>
        fonte(100 + i)
      );
      preparar([quebrado, ...cheia]);
      const wrapper = montar();
      await clicar('[data-acao="endereco"]');
      const campo = no('[data-site]');
      campo.value = 'https://loja.com.br/tabela';
      campo.dispatchEvent(new Event('input'));
      await clicar('[data-mandar-site]');
      expect(store.dispatch.mock.calls.map(chamada => chamada[0])).toEqual([
        'autonomiaSources/remove',
        'autonomiaSources/create',
      ]);
      expect(no('[data-erro-arquivo]')).toBeNull();
      wrapper.unmount();
    });

    it('with the base full, a material still in use is not swapped: the step is to take another one out', async () => {
      const emUso = fonte(9, {
        status: 'failed',
        motivo: 'ficou_a_anterior',
        review: { status: 'accepted', quality_score: 87, confidence: 0.9 },
      });
      const cheia = Array.from({ length: MAX_FONTES - 1 }, (_, i) =>
        fonte(100 + i)
      );
      preparar([emUso, ...cheia]);
      const wrapper = montar();
      await clicar('[data-acao="arquivo"]');
      escolherArquivo({ name: 'novo.pdf', size: 10 });
      await flushPromises();
      expect(store.dispatch).not.toHaveBeenCalledWith(
        'autonomiaSources/create',
        expect.anything()
      );
      expect(store.dispatch).not.toHaveBeenCalledWith(
        'autonomiaSources/remove',
        expect.anything()
      );
      expect(no('[data-erro-arquivo]')).not.toBeNull();
      wrapper.unmount();
    });
  });

  describe('aviso e nova leitura (#3532)', () => {
    it('the warning of a Ready material sends a new file without removing the good one', async () => {
      preparar([
        fonte(8, {
          source_type: 'link',
          reference: 'https://loja.com.br',
          motivo: 'aceito_com_aviso',
          review: { status: 'accepted', label: 'fraca', faltou: ['precos'] },
        }),
      ]);
      const wrapper = montar();
      await clicar('[data-aviso] [data-acao="arquivo"]');
      escolherArquivo({ name: 'precos.pdf', size: 10 });
      await flushPromises();
      expect(store.dispatch.mock.calls.map(chamada => chamada[0])).toEqual([
        'autonomiaSources/create',
      ]);
      wrapper.unmount();
    });

    it('asks the page to reread the list when the reading by itself is due', () => {
      vi.useFakeTimers();
      preparar([
        fonte(9, {
          status: 'failed',
          motivo: 'erro_nosso',
          nova_leitura_em: new Date(Date.now() + 60 * 60 * 1000).toISOString(),
        }),
      ]);
      const wrapper = montar();
      vi.advanceTimersByTime(60 * 60 * 1000);
      expect(wrapper.emitted('reler')).toBeUndefined();
      vi.advanceTimersByTime(61 * 1000);
      expect(wrapper.emitted('reler')).toHaveLength(1);
      wrapper.unmount();
      vi.useRealTimers();
    });
  });
});
