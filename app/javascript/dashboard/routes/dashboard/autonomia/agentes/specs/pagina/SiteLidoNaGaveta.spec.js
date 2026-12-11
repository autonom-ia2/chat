import { nextTick, reactive, ref } from 'vue';
import { mount, flushPromises } from '@vue/test-utils';
import MaterialLinha from '../../components/pagina/MaterialLinha.vue';
import UmProblemaPorVez from '../../components/pagina/UmProblemaPorVez.vue';
import GavetaOQueSabe from '../../components/pagina/GavetaOQueSabe.vue';
import { siteLido } from '../../utils/siteLido';
import { comFila } from './filaDaPagina';
import { oQuePrecisaDeVoce } from '../../utils/oQuePrecisaDeVoce';

// #3543 — o site lido inteiro na gaveta "O que {nome} sabe": nenhuma escolha antes de mandar, o nome curto com a
// contagem, "Ver as 12 páginas", a página que não abriu no relógio da linha (sem cartão), o cartão do teto com "Ler as
// que faltaram" e o "Usar só a página que colei" com confirmação.
const store = vi.hoisted(() => ({ dispatch: vi.fn(), state: null }));
vi.mock('dashboard/composables/store', async () => {
  const { computed } = await import('vue');
  return {
    useStore: () => store,
    useMapGetter: nome => computed(() => store.state?.[nome] ?? false),
  };
});

const no = seletor => document.querySelector(seletor);
const todos = seletor => [...document.querySelectorAll(seletor)];
const S = 'AGENTS.JORNADA.PAGINA.SABE';
const P = 'AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.SITE';
const paginas = n =>
  Array.from({ length: n }, (_, i) => ({
    titulo: `Página ${i}`,
    url: `https://hub2you.ai/p${i}`,
  }));
const site = (dados = {}, extra = {}) => ({
  id: 9,
  source_type: 'link',
  reference: 'https://hub2you.ai/planos?utm_source=ig',
  status: 'ready',
  review: { status: 'accepted', reviewed_at: '2026-12-10T12:00:00Z' },
  metadata: { site: { teto: 20, ...dados } },
  ...extra,
});
const linha = (fonte, props = {}) =>
  mount(MaterialLinha, {
    attachTo: document.body,
    props: {
      fonte,
      nomeAgente: 'Bia',
      podeGerenciar: true,
      estado: 'pronto',
      ...props,
    },
  });

describe('site lido inteiro', () => {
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

  describe('a linha do material', () => {
    it('opens the titles of the pages read, with aria-expanded', async () => {
      const wrapper = linha(site({ lidas: paginas(12), total: 12 }));
      expect(wrapper.get('[title]').text()).toBe('hub2you.ai');
      expect(wrapper.get('[data-estado-texto]').text()).toBe(
        `${S}.SITE_LIDO.PRONTO_COM_PAGINAS`
      );
      const ver = wrapper.get('[data-ver-paginas]');
      expect(ver.attributes('aria-expanded')).toBe('false');
      expect(wrapper.get('[data-paginas]').isVisible()).toBe(false);
      await ver.trigger('click');
      expect(ver.attributes('aria-expanded')).toBe('true');
      expect(ver.attributes('aria-controls')).toBe(
        wrapper.get('[data-paginas]').attributes('id')
      );
      expect(
        wrapper.findAll('[data-paginas] li').map(item => item.text())
      ).toHaveLength(12);
      expect(wrapper.text()).not.toContain('https://');
      wrapper.unmount();
    });

    it('with a single page says it found only this one, without a card or count', () => {
      const wrapper = linha(
        site({ lidas: paginas(1), total: 1, so_achei_esta: true })
      );
      expect(wrapper.get('[title]').text()).toBe('hub2you.ai');
      expect(wrapper.get('[data-uma-so]').text()).toBe(`${S}.SITE_LIDO.UMA_SO`);
      expect(wrapper.find('[data-ver-paginas]').exists()).toBe(false);
      wrapper.unmount();
    });

    it('says how many addresses of the site had nothing to read, so "1 página" never hides the others (#3665)', () => {
      const semTexto = n =>
        Array.from({ length: n }, (_, i) => ({
          titulo: null,
          url: `https://hub2you.ai/p${i}/`,
          motivo: 'redireciona',
        }));
      const wrapper = linha(
        site({ lidas: paginas(1), nao_lidas: semTexto(11), total: 1 })
      );
      expect(wrapper.get('[data-uma-pagina]').text()).toBe(
        `${S}.SITE_LIDO.UMA`
      );
      expect(wrapper.get('[data-nao-lidas]').text()).toBe(
        `${S}.SITE_LIDO.NAO_LIDAS`
      );
      wrapper.unmount();
      const lendo = linha(site({ lidas: [], nao_lidas: semTexto(2) }), {
        estado: 'lendo',
      });
      expect(lendo.find('[data-nao-lidas]').exists()).toBe(false);
      lendo.unmount();
    });

    const caida = (extra = {}) =>
      site({
        lidas: paginas(11),
        caiu: [{ titulo: '', url: 'https://hub2you.ai/contato' }],
        total: 12,
        ...extra,
      });

    it('a page that did not open stays on the clock of the line, without a card or button, while the new try is ahead', () => {
      const wrapper = linha(
        caida({ nova_tentativa_em: '2999-01-01T12:00:00Z' })
      );
      const contagem = wrapper.get('[data-caiu]');
      expect(contagem.text()).toBe(`${S}.SITE_LIDO.CAIU_CONTAGEM`);
      expect(contagem.find('.i-lucide-clock').exists()).toBe(true);
      expect(wrapper.get('[data-caiu-texto]').text()).toBe(
        `${S}.SITE_LIDO.CAIU_AGENDADO`
      );
      // O nome fica só com o domínio: o "11" não se repete.
      expect(wrapper.get('[title]').text()).toBe('hub2you.ai');
      expect(wrapper.find('[data-acao]').exists()).toBe(false);
      expect(wrapper.attributes('data-estado')).toBe('pronto');
      wrapper.unmount();
    });

    it('past the hour without news from the server, it says it is trying for 30 minutes, then shows the ways out', async () => {
      const wrapper = linha(
        caida({ nova_tentativa_em: '2026-12-10T15:40:00Z' }),
        { agora: Date.parse('2026-12-10T15:50:00Z'), podeContar: true }
      );
      expect(wrapper.get('[data-caiu-texto]').text()).toBe(
        `${S}.SITE_LIDO.CAIU_TENTANDO`
      );
      expect(wrapper.find('.i-lucide-triangle-alert').exists()).toBe(false);
      expect(wrapper.find('[data-acoes-do-caiu]').exists()).toBe(false);

      await wrapper.setProps({ agora: Date.parse('2026-12-10T16:11:00Z') });
      expect(wrapper.get('[data-caiu-texto]').text()).toBe(
        `${S}.SITE_LIDO.CAIU`
      );
      expect(
        wrapper
          .findAll('[data-acoes-do-caiu] [data-acao]')
          .map(acao => acao.attributes('data-acao'))
      ).toEqual(['contar', 'ler']);
      wrapper.unmount();
    });

    it('lists the pages that did not open again at the end of "Ver as N páginas", with the alert', async () => {
      const wrapper = linha(
        caida({
          desistiu: true,
          caiu: [
            { titulo: 'Contato', url: 'https://hub2you.ai/contato' },
            { titulo: '', url: 'https://hub2you.ai/festas' },
          ],
        })
      );
      await wrapper.get('[data-ver-paginas]').trigger('click');
      const caidas = wrapper.findAll('[data-pagina-caiu]');
      expect(caidas.map(item => item.get('.truncate').text())).toEqual([
        'Contato',
        'festas',
      ]);
      expect(caidas[1].get('.sr-only').text()).toBe(`${S}.SITE_LIDO.NAO_ABRIU`);
      expect(caidas[0].find('.i-lucide-triangle-alert').exists()).toBe(true);
      wrapper.unmount();
    });

    it('with only the pasted page read, the pages that did not open again still get the list', async () => {
      const wrapper = linha(
        site({
          lidas: paginas(1),
          caiu: [
            { titulo: '', url: 'https://hub2you.ai/festas' },
            { titulo: '', url: 'https://hub2you.ai/kits' },
          ],
          total: 3,
          desistiu: true,
        })
      );
      await wrapper.get('[data-ver-paginas]').trigger('click');
      expect(wrapper.findAll('[data-pagina-caiu]')).toHaveLength(2);
      wrapper.unmount();
    });

    it('once the continuation is on the list, the origin counts only the pages read', () => {
      const origem = linha(
        site({ lidas: paginas(20), de_fora: paginas(14), total: 34 }),
        { continuado: true }
      );
      expect(origem.get('[data-estado-texto]').text()).toBe(
        `${S}.SITE_LIDO.PRONTO_COM_PAGINAS`
      );
      origem.unmount();
    });

    it('shows the name of the continuation in up to two lines, never cut on one', () => {
      const wrapper = linha(site({ lidas: paginas(14), continua_de: 3 }));
      const nome = wrapper.get('[title]');
      expect(nome.text()).toBe(`${S}.SITE_LIDO.NOME_CONTINUACAO`);
      expect(nome.classes()).toContain('line-clamp-2');
      expect(nome.classes()).not.toContain('truncate');
      wrapper.unmount();
    });

    it('while reading a site, counts the pages, not the page of a PDF', () => {
      const lendo = linha(
        {
          ...site({ lidas: [] }, { status: 'processing' }),
          metadata: {
            site: { lidas: [] },
            progresso: { pagina: 3, total: 20 },
          },
        },
        { estado: 'lendo' }
      );
      expect(lendo.get('[data-estado-texto]').text()).toBe(
        `${S}.SITE_LIDO.LENDO_PAGINAS`
      );
      lendo.unmount();
    });

    it('when the new try also failed, the line shows the ways out itself, not only in the "⋯"', async () => {
      const wrapper = linha(caida({ desistiu: true }), { podeContar: true });
      expect(wrapper.get('[data-caiu-texto]').text()).toBe(
        `${S}.SITE_LIDO.CAIU`
      );
      const acoes = wrapper.findAll('[data-acoes-do-caiu] [data-acao]');
      expect(acoes.map(acao => acao.attributes('data-acao'))).toEqual([
        'contar',
        'ler',
      ]);
      await acoes[0].trigger('click');
      expect(wrapper.emitted('contar')).toHaveLength(1);
      await acoes[1].trigger('click');
      expect(wrapper.emitted('lerDeNovo')).toHaveLength(1);
      wrapper.unmount();

      const semGerenciar = linha(caida({ desistiu: true }), {
        podeContar: true,
        podeGerenciar: false,
      });
      expect(semGerenciar.find('[data-acoes-do-caiu]').exists()).toBe(false);
      semGerenciar.unmount();
    });

    it('the "⋯" offers only the pasted page, and the whole site to go back', async () => {
      const todo = linha(site({ lidas: paginas(12) }));
      await todo.get('[aria-haspopup="menu"]').trigger('click');
      const itens = () =>
        todos('[role="menuitem"]').map(item => item.textContent.trim());
      expect(itens()).toContain(`${S}.SITE_LIDO.USAR_SO_A_COLADA`);
      todos('[role="menuitem"]')[1].click();
      expect(todo.emitted('usarSoAColada')).toHaveLength(1);
      todo.unmount();

      const soEla = linha(site({ lidas: paginas(1), so_a_colada: true }));
      expect(soEla.get('[data-so-a-colada]').text()).toBe(
        `${S}.SITE_LIDO.SO_A_COLADA`
      );
      await soEla.get('[aria-haspopup="menu"]').trigger('click');
      expect(itens()).toContain(`${S}.SITE_LIDO.LER_O_SITE_TODO`);
      expect(itens()).toContain(`${S}.SITE_LIDO.LER_ESTA_DE_NOVO`);
      expect(itens()).not.toContain(`${S}.LER_DE_NOVO`);
      expect(itens()).not.toContain(`${S}.SITE_LIDO.USAR_SO_A_COLADA`);
      soEla.unmount();
    });
  });

  it('the ceiling card says how many were read, names the ones left out and reads the rest by itself', async () => {
    const fonte = site({ lidas: paginas(20), de_fora: paginas(14), total: 34 });
    const wrapper = mount(UmProblemaPorVez, {
      props: {
        problemas: [
          {
            id: 'paginas-9',
            tipo: 'paginas_de_fora',
            fontes: [9],
            site: siteLido(fonte),
          },
        ],
        nome: 'Bia',
        podeGerenciar: true,
      },
    });
    expect(wrapper.get('[data-titulo]').text()).toBe(`${P}.TITULO`);
    expect(wrapper.get('[data-texto]').text()).toBe(`${P}.TEXTO`);
    expect(wrapper.findAll('[data-de-fora] li')).toHaveLength(6);
    expect(wrapper.get('[data-de-fora-mais]').text()).toBe(`${P}.E_MAIS`);
    expect(wrapper.find('[data-acao="mandar-novo"]').exists()).toBe(false);
    const ler = wrapper.get('[data-acao="ler-as-que-faltaram"]');
    expect(ler.attributes('aria-describedby')).toBe(
      wrapper.get('[data-ler-nota]').attributes('id')
    );
    await ler.trigger('click');
    expect(wrapper.emitted('lerAsQueFaltaram')[0]).toEqual([9, 'paginas-9']);
    expect(wrapper.find('[data-pular]').exists()).toBe(true);
  });

  it('the page that did not open again gets the card, with the conversation first', async () => {
    const fonte = site({
      lidas: paginas(11),
      caiu: [{ titulo: 'Contato', url: 'https://hub2you.ai/contato' }],
      total: 12,
      desistiu: true,
    });
    const wrapper = mount(UmProblemaPorVez, {
      props: {
        problemas: [
          {
            id: 'site-caiu-9',
            tipo: 'site_caiu',
            fontes: [9],
            site: siteLido(fonte),
          },
        ],
        nome: 'Bia',
        podeGerenciar: true,
        podeContar: true,
      },
    });
    expect(wrapper.get('[data-titulo]').text()).toBe(
      'AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.SITE_CAIU.TITULO'
    );
    expect(
      wrapper.findAll('[data-acao]').map(acao => acao.attributes('data-acao'))
    ).toEqual(['contar', 'ler']);
    await wrapper.get('[data-acao="ler"]').trigger('click');
    expect(wrapper.emitted('lerDeNovo')[0]).toEqual([9, 'site-caiu-9']);
    expect(wrapper.find('[data-continua]').exists()).toBe(false);
  });

  describe('na gaveta', () => {
    const montar = (fontes, props = {}) =>
      mount(GavetaOQueSabe, {
        attachTo: document.body,
        props: comFila({
          agente: { id: 7, name: 'Bia' },
          nome: 'Bia',
          podeGerenciar: true,
          fase2: true,
          fontes,
          ...props,
        }),
      });

    it('before sending there is no choice: only the field, Mandar and the line tied to the field', async () => {
      const wrapper = montar([]);
      no('[data-mandar]').click();
      await nextTick();
      const dica = no('[data-site-dica]');
      expect(dica.textContent.trim()).toBe(`${S}.SITE_DICA`);
      expect(no('[data-site]').getAttribute('aria-describedby')).toBe(dica.id);
      expect(no('[data-adicionar] [role="switch"]')).toBeNull();
      expect(no('[data-adicionar] [role="radio"]')).toBeNull();
      wrapper.unmount();
    });

    it('opens the field right under the summary, before the cards, and the footer only closes it', async () => {
      const conferencias = {
        problemas: ref([]),
        lido: ref(true),
        erro: ref(false),
        ler: vi.fn(),
        resolver: vi.fn(),
      };
      const wrapper = montar(
        [
          site({
            lidas: paginas(11),
            caiu: [{ titulo: 'Contato', url: 'https://hub2you.ai/contato' }],
            desistiu: true,
          }),
        ],
        { conferencias }
      );
      const mandar = no('[data-mandar]');
      expect(mandar.textContent.trim()).toBe(`${S}.MANDAR`);
      mandar.click();
      await nextTick();
      const bloco = no('[data-adicionar]');
      const cartao = no('[data-um-problema]');
      expect(
        // eslint-disable-next-line no-bitwise
        bloco.compareDocumentPosition(cartao) & Node.DOCUMENT_POSITION_FOLLOWING
      ).toBeTruthy();
      expect(mandar.textContent.trim()).toBe('AGENTS.JORNADA.COMUM.FECHAR');
      expect(mandar.getAttribute('aria-expanded')).toBe('true');
      mandar.click();
      await nextTick();
      expect(no('[data-adicionar]')).toBeNull();
      wrapper.unmount();
    });

    it('"Ler as que faltaram" creates one more site from this one and the card goes away', async () => {
      const fonte = site({
        lidas: paginas(20),
        de_fora: paginas(14),
        total: 34,
      });
      const conferencias = {
        problemas: ref([
          { id: 'paginas-9', tipo: 'paginas_de_fora', fontes: [9] },
        ]),
        lido: ref(true),
        erro: ref(false),
        ler: vi.fn(),
        resolver: vi.fn(),
      };
      const wrapper = montar([fonte], { conferencias });
      no('[data-acao="ler-as-que-faltaram"]').click();
      await flushPromises();
      expect(store.dispatch).toHaveBeenCalledWith('autonomiaSources/create', {
        agentId: 7,
        descriptor: {
          url: fonte.reference,
          continuaDe: 9,
          kind: 'knowledge',
        },
      });
      // #3675 — a página tira o site da fila na hora (`continuou`) e passa a fila nova para a gaveta.
      expect(wrapper.emitted('continuou')).toEqual([[9]]);
      await wrapper.setProps({
        fila: oQuePrecisaDeVoce({
          fontes: [fonte],
          problemas: conferencias.problemas.value,
          continuados: [9],
        }),
      });
      expect(no('[data-um-problema]')).toBeNull();
      const aviso = no('[data-aviso-do-cartao]');
      expect(aviso.textContent.trim()).toBe(
        `${S}.SITE_LIDO.LENDO_AS_QUE_FALTARAM`
      );
      expect(document.activeElement).toBe(aviso);
      wrapper.unmount();
    });

    it('builds the card of a site page that did not open again', () => {
      const conferencias = {
        problemas: ref([]),
        lido: ref(true),
        erro: ref(false),
        ler: vi.fn(),
        resolver: vi.fn(),
      };
      const wrapper = montar(
        [
          site({
            lidas: paginas(11),
            caiu: [{ titulo: 'Contato', url: 'https://hub2you.ai/contato' }],
            desistiu: true,
          }),
        ],
        { conferencias }
      );
      expect(no('[data-um-problema]').dataset.tipo).toBe('site_caiu');
      wrapper.unmount();
    });

    it('"Usar só a página que colei" asks first, then rereads only the pasted page', async () => {
      const wrapper = montar([site({ lidas: paginas(12) })]);
      no('[aria-haspopup="menu"]').click();
      await nextTick();
      todos('[role="menuitem"]')
        .find(item => item.textContent.includes('USAR_SO_A_COLADA'))
        .click();
      await nextTick();
      expect(store.dispatch).not.toHaveBeenCalled();
      expect(document.body.textContent).toContain(
        `${S}.SITE_LIDO.SO_A_COLADA_TITULO`
      );
      no('dialog[open] [data-confirmar]').click();
      await flushPromises();
      expect(store.dispatch).toHaveBeenCalledWith('autonomiaSources/resync', {
        agentId: 7,
        sourceId: 9,
        soAColada: true,
      });
      wrapper.unmount();
    });
  });
});
