import { mount, flushPromises } from '@vue/test-utils';
import BaseDaCriacao from '../../components/criar/BaseDaCriacao.vue';
import MaterialLinha from '../../components/pagina/MaterialLinha.vue';

// #1503 — a caixa "Base de conhecimento de {nome}" da etapa Conte. Os estados vêm da conversa
// (estadoDoMaterial); a caixa só os mostra e emite o que a pessoa fez.
const ESTADOS = {
  1: 'pronto',
  2: 'lendo',
  3: 'atencao',
  4: 'fila',
  5: 'grande',
  6: 'enviando',
};
const material = (id, extra = {}) => ({
  id,
  nome: `arquivo-${id}.pdf`,
  tipo: 'arquivo',
  ...extra,
});
const VARIOS = [
  material(1, { nome: 'Cardápio.pdf' }),
  material(2, { nome: 'www.loja.com.br', tipo: 'site' }),
  material(3, { nome: 'Tabela.xlsx' }),
  material(4, { nome: 'Regras.docx' }),
  material(5, { nome: 'Catálogo.pdf' }),
  material(6, { nome: 'Horários.pdf' }),
];

const montar = props =>
  mount(BaseDaCriacao, {
    attachTo: document.body,
    props: {
      nome: 'Duda',
      itens: [],
      estadoDoMaterial: item => ESTADOS[item.id] || 'lendo',
      podeGerenciar: true,
      ...props,
    },
  });

const escolherArquivo = async (wrapper, arquivo) => {
  const seletor = wrapper.get('[data-base-seletor]');
  Object.defineProperty(seletor.element, 'files', {
    value: [arquivo],
    configurable: true,
  });
  await seletor.trigger('change');
};
const arquivoDe = (nome, tamanho = 1000) => {
  const arquivo = new File(['x'], nome, { type: 'application/pdf' });
  Object.defineProperty(arquivo, 'size', { value: tamanho });
  return arquivo;
};
const linha = (wrapper, id) => wrapper.get(`[data-material-id="${id}"]`);
const abrirTirar = async (wrapper, id) => {
  await linha(wrapper, id).get('[aria-haspopup]').trigger('click');
  await flushPromises();
  const tirar = [...document.querySelectorAll('[role="menuitem"]')].find(item =>
    item.textContent.includes('AGENTS.JORNADA.PAGINA.SABE.TIRAR')
  );
  tirar.click();
  await flushPromises();
};

describe('BaseDaCriacao', () => {
  afterEach(() => {
    document.body.innerHTML = '';
  });

  it('shows the title with the agent name and, empty, one sentence and one button', () => {
    const wrapper = montar();
    expect(wrapper.get('h2').text()).toBe('AGENTS.JORNADA.CRIAR.BASE.TITULO');
    expect(wrapper.get('[data-base-vazia]').text()).toBe(
      'AGENTS.JORNADA.CRIAR.BASE.VAZIO'
    );
    expect(wrapper.find('[data-base-lista]').exists()).toBe(false);
    const botoes = wrapper.findAll('button');
    expect(botoes).toHaveLength(1);
    expect(botoes[0].text()).toBe('AGENTS.JORNADA.CRIAR.BASE.ADICIONAR');
    expect(botoes[0].classes()).toContain('min-h-11');
  });

  it('shows each item with its state in words: reading, ready or with a problem', () => {
    const wrapper = montar({ itens: VARIOS });
    const estados = wrapper
      .findAll('[data-fonte]')
      .map(item => item.attributes('data-estado'));
    // enviando e na fila também são "lendo" para quem olha a caixa.
    expect(estados).toEqual([
      'pronto',
      'lendo',
      'falha',
      'lendo',
      'falha',
      'lendo',
    ]);
    expect(linha(wrapper, 1).text()).toContain(
      'AGENTS.JORNADA.PAGINA.SABE.PRONTO'
    );
    expect(linha(wrapper, 2).text()).toContain(
      'AGENTS.JORNADA.PAGINA.SABE.LENDO'
    );
    expect(linha(wrapper, 3).text()).toContain(
      'AGENTS.JORNADA.PAGINA.SABE.FALHA_ARQUIVO'
    );
    // Grande demais: o texto diz o que fazer, não "não consegui ler".
    expect(linha(wrapper, 5).text()).toContain(
      'AGENTS.JORNADA.CRIAR.BASE.GRANDE_TEXTO'
    );
    expect(wrapper.find('[data-base-vazia]').exists()).toBe(false);
  });

  it('shows one icon per kind: a globe for a website, a page for a file', () => {
    const wrapper = montar({ itens: VARIOS.slice(0, 2) });
    expect(linha(wrapper, 1).find('.i-lucide-file-text').exists()).toBe(true);
    expect(linha(wrapper, 2).find('.i-lucide-globe').exists()).toBe(true);
    expect(linha(wrapper, 2).text()).toContain('www.loja.com.br');
  });

  it('never offers "read again" while creating (only remove)', async () => {
    const wrapper = montar({ itens: VARIOS.slice(1, 2) });
    await linha(wrapper, 2).get('[aria-haspopup]').trigger('click');
    await flushPromises();
    const itens = [...document.querySelectorAll('[role="menuitem"]')].map(
      item => item.textContent.trim()
    );
    expect(itens).toEqual(['AGENTS.JORNADA.PAGINA.SABE.TIRAR']);
  });

  it('adds a file through the box', async () => {
    const wrapper = montar();
    await wrapper.get('[data-base-adicionar-botao]').trigger('click');
    expect(
      wrapper.get('[data-base-adicionar-botao]').attributes('aria-expanded')
    ).toBe('true');
    expect(document.activeElement).toBe(
      wrapper.get('[data-base-arquivo]').element
    );
    const arquivo = arquivoDe('Cardápio.pdf');
    await escolherArquivo(wrapper, arquivo);
    expect(wrapper.emitted('anexar')).toEqual([[arquivo, null]]);
    await flushPromises();
    expect(wrapper.find('[data-base-adicionar]').exists()).toBe(false);
    // O painel sumiu: o foco volta ao botão de adicionar, não cai no body.
    expect(document.activeElement).toBe(
      wrapper.get('[data-base-adicionar-botao]').element
    );
    expect(wrapper.get('[data-base-anuncio]').text()).toBe(
      'AGENTS.JORNADA.CRIAR.BASE.ENTROU'
    );
  });

  it('refuses a file over its limit and the 31st item before sending', async () => {
    const grande = montar();
    await escolherArquivo(grande, arquivoDe('Grande.pdf', 51 * 1024 * 1024));
    expect(grande.emitted('anexar')).toBeUndefined();
    expect(grande.get('[data-base-aviso]').text()).toContain(
      'AGENTS.JORNADA.PAGINA.SABE.GRANDE'
    );

    const cheia = montar({
      itens: Array.from({ length: 30 }, (_, i) =>
        material(100 + i, { estado: 'base', fonteId: 500 + i })
      ),
    });
    await escolherArquivo(cheia, arquivoDe('Mais um.pdf'));
    expect(cheia.emitted('anexar')).toBeUndefined();
    expect(cheia.get('[data-base-aviso]').text()).toContain(
      'AGENTS.JORNADA.PAGINA.SABE.LIMITE_ARQUIVO'
    );
  });

  it('adds a website, checking the address without sending a wrong one', async () => {
    const wrapper = montar();
    await wrapper.get('[data-base-adicionar-botao]').trigger('click');
    const campo = wrapper.get('[data-base-site]');
    await campo.setValue('minha loja');
    await wrapper.get('[data-base-adicionar] form').trigger('submit');
    expect(wrapper.emitted('site')).toBeUndefined();
    expect(wrapper.get('[data-base-erro-site]').text()).toBe(
      'AGENTS.JORNADA.PAGINA.SABE.SITE_ERRO'
    );
    expect(campo.attributes('aria-invalid')).toBe('true');

    await campo.setValue('www.loja.com.br');
    await wrapper.get('[data-base-adicionar] form').trigger('submit');
    expect(wrapper.emitted('site')).toEqual([
      ['https://www.loja.com.br/', null],
    ]);
    await flushPromises();
    expect(wrapper.find('[data-base-adicionar]').exists()).toBe(false);
    expect(document.activeElement).toBe(
      wrapper.get('[data-base-adicionar-botao]').element
    );
  });

  it('asks inside the row before removing, and removes only on "Remove"', async () => {
    const confirmar = vi.spyOn(window, 'confirm');
    const wrapper = montar({ itens: VARIOS.slice(0, 2) });
    await abrirTirar(wrapper, 1);

    const caixa = linha(wrapper, 1).get('[data-confirmar-tirar]');
    expect(caixa.attributes('role')).toBe('group');
    expect(caixa.text()).toContain('AGENTS.JORNADA.CRIAR.BASE.TIRAR_TITULO');
    expect(caixa.text()).toContain('AGENTS.JORNADA.CRIAR.BASE.TIRAR_TEXTO');
    expect(document.activeElement).toBe(
      caixa.get('[data-cancelar-tirar]').element
    );
    expect(wrapper.emitted('tirar')).toBeUndefined();
    expect(confirmar).not.toHaveBeenCalled();

    await caixa.get('[data-sim-tirar]').trigger('click');
    await flushPromises();
    expect(wrapper.emitted('tirar')).toEqual([[VARIOS[0]]]);
    expect(wrapper.find('[data-confirmar-tirar]').exists()).toBe(false);
    expect(document.activeElement).toBe(
      wrapper.get('[data-base-adicionar-botao]').element
    );
    expect(wrapper.get('[data-base-anuncio]').text()).toBe(
      'AGENTS.JORNADA.CRIAR.BASE.TIROU'
    );
    confirmar.mockRestore();
  });

  it('cancels the removal with the button or Esc, and gives focus back to the row', async () => {
    const wrapper = montar({ itens: VARIOS.slice(0, 2) });
    await abrirTirar(wrapper, 2);
    await linha(wrapper, 2).get('[data-cancelar-tirar]').trigger('click');
    await flushPromises();
    expect(wrapper.find('[data-confirmar-tirar]').exists()).toBe(false);
    expect(document.activeElement).toBe(
      linha(wrapper, 2).get('[aria-haspopup]').element
    );

    await abrirTirar(wrapper, 2);
    await linha(wrapper, 2)
      .get('[data-confirmar-tirar]')
      .trigger('keydown', { key: 'Escape' });
    await flushPromises();
    expect(wrapper.find('[data-confirmar-tirar]').exists()).toBe(false);
    expect(wrapper.emitted('tirar')).toBeUndefined();
  });

  it('"send another" opens the file picker for a file and the address field for a site', async () => {
    const wrapper = montar({
      itens: [material(3), material(7, { nome: 'loja.com', tipo: 'site' })],
      estadoDoMaterial: () => 'atencao',
    });
    const clique = vi.spyOn(
      wrapper.get('[data-base-seletor]').element,
      'click'
    );
    await linha(wrapper, 3).get('[data-mandar-outro]').trigger('click');
    expect(clique).toHaveBeenCalledTimes(1);

    await linha(wrapper, 7).get('[data-mandar-outro]').trigger('click');
    await flushPromises();
    expect(document.activeElement).toBe(
      wrapper.get('[data-base-site]').element
    );
  });

  it('a view-only seat sees the base without any writing action', () => {
    const wrapper = montar({ itens: VARIOS, podeGerenciar: false });
    expect(wrapper.findAll('[data-fonte]')).toHaveLength(6);
    expect(wrapper.find('[data-base-adicionar-botao]').exists()).toBe(false);
    expect(wrapper.find('[data-base-seletor]').exists()).toBe(false);
    expect(wrapper.find('[aria-haspopup]').exists()).toBe(false);
    expect(wrapper.find('[data-mandar-outro]').exists()).toBe(false);
  });

  it('shows the reading error with one way out', async () => {
    const wrapper = montar({ erroAoLer: true });
    const erro = wrapper.get('[data-base-erro]');
    expect(erro.text()).toContain('AGENTS.JORNADA.CRIAR.BASE.ERRO_LER');
    expect(erro.text()).toContain(
      'AGENTS.JORNADA.CRIAR.BASE.ERRO_LER_GARANTIA'
    );
    expect(wrapper.find('[data-base-vazia]').exists()).toBe(false);
    await erro.get('button').trigger('click');
    expect(wrapper.emitted('reler')).toHaveLength(1);
  });

  it('inside the phone drawer it drops its own frame and title (the drawer has them)', () => {
    const wrapper = montar({ naGaveta: true });
    expect(wrapper.find('h2').exists()).toBe(false);
    expect(wrapper.get('[data-base]').attributes('aria-label')).toBe(
      'AGENTS.JORNADA.CRIAR.BASE.TITULO'
    );
    expect(wrapper.get('[data-base]').classes()).not.toContain('ring-1');
  });

  it('counts only what takes a place on the server toward the limit', async () => {
    const itens = [
      ...Array.from({ length: 29 }, (_, i) =>
        material(100 + i, { fonteId: 500 + i })
      ),
      material(200, { estado: 'grande' }),
      material(201, { estado: 'atencao' }),
    ];
    const wrapper = montar({
      itens,
      estadoDoMaterial: m => m.estado || 'pronto',
    });
    await escolherArquivo(wrapper, arquivoDe('Cabe.pdf'));
    expect(wrapper.emitted('anexar')).toHaveLength(1);
  });

  it('shows the over-the-limit item as a problem that says why', () => {
    const wrapper = montar({
      itens: [material(9)],
      estadoDoMaterial: () => 'limite',
    });
    expect(linha(wrapper, 9).attributes('data-estado')).toBe('falha');
    expect(linha(wrapper, 9).text()).toContain(
      'AGENTS.JORNADA.PAGINA.SABE.LIMITE'
    );
  });

  it('says, also to the screen reader, when an item could not be removed', async () => {
    const wrapper = montar({ itens: VARIOS.slice(0, 1) });
    await wrapper.setProps({ falhaAoTirar: { nome: 'Cardápio.pdf' } });
    const aviso = wrapper.get('[data-base-falha-tirar]');
    expect(aviso.attributes('role')).toBe('alert');
    expect(aviso.text()).toContain('AGENTS.JORNADA.CRIAR.BASE.TIRAR_ERRO');
    expect(aviso.text()).toContain(
      'AGENTS.JORNADA.CRIAR.BASE.TIRAR_ERRO_GARANTIA'
    );
    expect(wrapper.get('[data-base-anuncio]').text()).toBe(
      'AGENTS.JORNADA.CRIAR.BASE.TIRAR_ERRO'
    );
  });

  it('talks about "the agent" while it has no name yet', async () => {
    const wrapper = montar({ semNome: true, itens: VARIOS.slice(0, 1) });
    expect(wrapper.get('h2').text()).toBe(
      'AGENTS.JORNADA.CRIAR.BASE.TITULO_SEM_NOME'
    );
    expect(wrapper.text()).toContain(
      'AGENTS.JORNADA.CRIAR.BASE.TEXTO_SEM_NOME'
    );
    expect(wrapper.get('[data-base-lista]').attributes('aria-label')).toBe(
      'AGENTS.JORNADA.CRIAR.BASE.LISTA_SEM_NOME'
    );
    await abrirTirar(wrapper, 1);
    expect(wrapper.get('[data-confirmar-tirar]').text()).toContain(
      'AGENTS.JORNADA.CRIAR.BASE.TIRAR_TEXTO_SEM_NOME'
    );
  });

  it('wraps long names in two lines here (the agent page keeps one line)', () => {
    const wrapper = montar({ itens: VARIOS.slice(0, 1) });
    const nome = linha(wrapper, 1).get('[title]');
    expect(nome.classes()).toContain('line-clamp-2');
    expect(nome.classes()).not.toContain('truncate');
  });

  it('the agent page drawer keeps the name in one line (MaterialLinha default)', () => {
    const linhaDaPagina = mount(MaterialLinha, {
      props: {
        fonte: { id: 1, reference: 'Cardápio.pdf', source_type: 'pdf' },
        nomeAgente: 'Duda',
      },
    });
    const nome = linhaDaPagina.get('[title]');
    expect(nome.classes()).toContain('truncate');
    expect(nome.classes()).not.toContain('line-clamp-2');
  });

  it('never renders a native select', () => {
    const wrapper = montar({ itens: VARIOS });
    expect(wrapper.find('select').exists()).toBe(false);
  });

  // #3532 — o motivo do servidor na caixa da criação: "Contar na conversa" vai ao campo da conversa, "Corrigir o
  // endereço" põe o endereço no campo do site, e o novo entra no lugar do antigo.
  describe('com o motivo do servidor', () => {
    const site = material(3, {
      nome: 'loja.com.br/precos',
      tipo: 'site',
      fonteId: 30,
    });
    const fontes = {
      30: {
        id: 30,
        source_type: 'link',
        reference: 'https://loja.com.br/precos',
        status: 'failed',
        motivo: 'site_nao_existe',
      },
      31: {
        id: 31,
        source_type: 'pdf',
        reference: 'Regras.pdf',
        status: 'failed',
        motivo: 'site_fechado',
      },
    };
    const comFontes = itens =>
      montar({ itens, fonteDoMaterial: item => fontes[item.fonteId] || null });

    it('fixes the address in place: the field comes filled and the corrected site replaces the old one', async () => {
      const wrapper = comFontes([site]);
      await linha(wrapper, 3).get('[data-acao="endereco"]').trigger('click');
      await flushPromises();
      const campo = wrapper.get('[data-base-site]');
      expect(campo.element.value).toBe('https://loja.com.br/precos');
      await campo.setValue('https://loja.com.br/tabela');
      await wrapper.get('[data-base-mandar-site]').trigger('click');
      // O antigo vai junto: quem sobe tira o antigo só depois de o novo entrar.
      expect(wrapper.emitted('site')[0]).toEqual([
        'https://loja.com.br/tabela',
        site,
      ]);
      expect(wrapper.emitted('tirar')).toBeUndefined();
      wrapper.unmount();
    });

    it('sends the person to the conversation field', async () => {
      const arquivo = material(3, { nome: 'Regras.pdf', fonteId: 31 });
      const wrapper = comFontes([arquivo]);
      await linha(wrapper, 3).get('[data-acao="contar"]').trigger('click');
      expect(wrapper.emitted('contar')).toHaveLength(1);
      wrapper.unmount();
    });

    it('a new file sent from the line replaces the one that could not be read', async () => {
      const arquivo = material(3, { nome: 'Regras.pdf', fonteId: 31 });
      const wrapper = comFontes([arquivo]);
      await linha(wrapper, 3).get('[data-acao="arquivo"]').trigger('click');
      await escolherArquivo(wrapper, arquivoDe('Regras-nova.pdf'));
      expect(wrapper.emitted('anexar')[0][1]).toEqual(arquivo);
      expect(wrapper.emitted('tirar')).toBeUndefined();
      wrapper.unmount();
    });

    it('calls the unnamed draft "the agent" in the texts', () => {
      const wrapper = montar({
        itens: [material(3, { nome: 'Regras.pdf', fonteId: 31 })],
        fonteDoMaterial: item => fontes[item.fonteId],
        semNome: true,
      });
      expect(wrapper.findComponent(MaterialLinha).props('nomeAgente')).toBe(
        'AGENTS.JORNADA.PAGINA.SABE.MOTIVO.O_AGENTE'
      );
      wrapper.unmount();
    });
  });
});
