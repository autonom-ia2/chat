import { flushPromises, mount } from '@vue/test-utils';
import AutomacoesAPI from 'dashboard/api/autonomia/automacoes';
import LivreEnsaio from '../components/LivreEnsaio.vue';
import { linhasDoEnsaio } from '../ensaio';

// #2498 — Ensaiar: a salva sem mudança ensaia a versão dela (sem receita no
// corpo); rascunho e nova mandam a receita. O "se" diz o que vale hoje, o
// "esperar até" mostra os dois caminhos e a mensagem sem a flag avisa que não
// sairia. Receita com problema mostra as frases da API.
const t = (chave, valores) =>
  valores ? `${chave}(${Object.values(valores).join(',')})` : chave;

vi.mock('vue-i18n', () => ({
  useI18n: () => ({ t, locale: { value: 'pt_BR' } }),
}));
vi.mock('dashboard/api/autonomia/automacoes', () => ({
  default: { ensaiar: vi.fn() },
}));

const CATALOGO = {
  gatilhos: [],
  operadores: [],
  unidades: [],
  valores: [],
  passos: [
    { tipo: 'parar', grupo: 'CONTROLE', frase: 'PARAR', campos: [] },
    { tipo: 'mensagem', grupo: 'FALAR', frase: 'MENSAGEM', campos: [] },
  ],
};

const RECEITA = {
  gatilho: { tipo: 'conversa.resolvida' },
  passos: [
    { id: 'm1', tipo: 'mensagem', texto: ['Oi'] },
    { id: 'p1', tipo: 'parar' },
  ],
};

const conversa = (id, extra = {}) => ({
  conversa_id: id,
  nome: `Contato ${id}`,
  ultima_atividade: '2026-11-04T10:00:00Z',
  entraria: true,
  motivo: null,
  passos: [
    { id: 'm1', tipo: 'mensagem', faria: 'mensagem', dados: { texto: 'Oi' } },
    { id: 'p1', tipo: 'parar', faria: 'parar', dados: {} },
  ],
  ...extra,
});

const montar = (props = {}) =>
  mount(LivreEnsaio, {
    props: { automacaoId: 5, receita: RECEITA, catalogo: CATALOGO, ...props },
    global: { mocks: { $t: t } },
  });

describe('LivreEnsaio', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    Element.prototype.scrollIntoView = vi.fn();
    window.matchMedia = vi.fn(() => ({ matches: false }));
  });

  it('a salva sem mudança ensaia a versão dela, sem mandar a receita', async () => {
    AutomacoesAPI.ensaiar.mockResolvedValueOnce({
      data: { conversas: [conversa(1)], outras: [] },
    });
    const wrapper = montar();
    await flushPromises();

    expect(AutomacoesAPI.ensaiar).toHaveBeenCalledWith(5, {
      receita: undefined,
      conversaId: undefined,
    });
    expect(wrapper.find('[data-casaram]').text()).toBe('1');
    expect(wrapper.find('[data-balao]').text()).toBe('Oi');
  });

  // Gatilho de etiqueta sem etiqueta escolhida: o motor só entra quando uma
  // etiqueta é posta; a lista vira exemplos, sem contagem e sem "entraria".
  it('na etiqueta sem etiqueta escolhida, diz que a lista é de exemplos', async () => {
    AutomacoesAPI.ensaiar.mockResolvedValueOnce({
      data: {
        conversas: [conversa(1)],
        outras: [],
        qualquer_etiqueta: 'posta',
      },
    });
    const wrapper = montar();
    await flushPromises();

    expect(wrapper.find('[data-qualquer-etiqueta]').text()).toBe(
      'AUTOMACAO_LIVRE.ENSAIO.QUALQUER_ETIQUETA.POSTA'
    );
    expect(wrapper.find('[data-casaram]').exists()).toBe(false);
    expect(wrapper.find('[data-ensaio-item]').text()).toContain(
      'AUTOMACAO_LIVRE.ENSAIO.PODERIA_ENTRAR'
    );
    expect(wrapper.find('[data-ensaio-item]').text()).not.toContain(
      'AUTOMACAO_LIVRE.ENSAIO.ENTRARIA'
    );
  });

  it('com rascunho, e na nova, manda a receita da tela', async () => {
    AutomacoesAPI.ensaiar.mockResolvedValue({
      data: { conversas: [], outras: [] },
    });
    montar({ rascunho: true });
    montar({ automacaoId: null });
    await flushPromises();

    expect(AutomacoesAPI.ensaiar.mock.calls).toEqual([
      [5, { receita: RECEITA, conversaId: undefined }],
      [null, { receita: RECEITA, conversaId: undefined }],
    ]);
  });

  it('a conversa que não entraria diz por quê', async () => {
    AutomacoesAPI.ensaiar.mockResolvedValueOnce({
      data: {
        conversas: [conversa(1, { entraria: false, motivo: 'spam' })],
        outras: [],
      },
    });
    const wrapper = montar();
    await flushPromises();

    expect(wrapper.find('[data-nao-entra]').text()).toBe(
      'AUTOMACAO_LIVRE.ENSAIO.FORA.SPAM'
    );
  });

  // #3482: fora do "Só se", qual condição passou e qual não, também dentro do grupo.
  it('fora do "Só se", diz qual condição passou e qual não, dentro do grupo também', async () => {
    const fora = {
      campo: { $valor: 'conversa.no_horario' },
      op: 'igual',
      valor: false,
    };
    const auto = {
      campo: { $valor: 'card.anuncio' },
      op: 'contem',
      valor: 'auto',
    };
    const receita = {
      ...RECEITA,
      gatilho: {
        tipo: 'conversa.resolvida',
        filtros: [fora, { alguma: [auto, auto] }],
      },
    };
    AutomacoesAPI.ensaiar.mockResolvedValueOnce({
      data: {
        conversas: [
          conversa(1, {
            entraria: false,
            motivo: 'fora_do_filtro',
            passos: [],
            filtros: [
              { passou: true },
              { passou: false, filhas: [{ passou: false }, { passou: false }] },
            ],
          }),
        ],
        outras: [],
      },
    });
    const wrapper = montar({ receita });
    await flushPromises();

    const linhas = wrapper.findAll('[data-ensaio-filtro]');
    expect(linhas).toHaveLength(4);
    expect(linhas[0].text()).toContain('AUTOMACAO_LIVRE.E_OU.PASSOU');
    expect(linhas[1].text()).toContain(
      'AUTOMACAO_LIVRE.E_OU.ENSAIO_ALGUMA_NAO'
    );
    expect(linhas[2].classes()).toContain('ms-6');
  });

  it('se o resultado não bate com a receita da tela, fica só a frase de sempre', async () => {
    AutomacoesAPI.ensaiar.mockResolvedValueOnce({
      data: {
        conversas: [
          conversa(1, {
            entraria: false,
            motivo: 'fora_do_filtro',
            passos: [],
            filtros: [{ passou: false }],
          }),
        ],
        outras: [],
      },
    });
    const wrapper = montar();
    await flushPromises();

    expect(wrapper.find('[data-nao-entra]').exists()).toBe(true);
    expect(wrapper.find('[data-ensaio-filtros]').exists()).toBe(false);
  });

  // #2631: no gatilho de card a lista é de cards, e o card sem a reunião do
  // gatilho diz que não há reunião.
  it('no gatilho de card, fala de cards e diz quando falta a reunião', async () => {
    AutomacoesAPI.ensaiar.mockResolvedValueOnce({
      data: {
        alvo: 'card',
        conversas: [
          conversa(7, {
            nome: 'Renovação',
            entraria: false,
            motivo: 'sem_reuniao',
          }),
        ],
        outras: [],
      },
    });
    const wrapper = montar();
    await flushPromises();

    expect(wrapper.text()).toContain('AUTOMACAO_LIVRE.ENSAIO.QUANTOS_CARDS(1)');
    expect(wrapper.find('[data-ensaio-passos]').text()).toContain(
      'AUTOMACAO_LIVRE.ENSAIO.NO_CARD(Renovação)'
    );
    expect(wrapper.find('[data-nao-entra]').text()).toBe(
      'AUTOMACAO_LIVRE.ENSAIO.FORA.SEM_REUNIAO'
    );
  });

  // G10: no gatilho de etiqueta no contato a lista é de contatos.
  it('no gatilho de contato, fala de contatos', async () => {
    AutomacoesAPI.ensaiar.mockResolvedValueOnce({
      data: {
        alvo: 'contato',
        conversas: [conversa(9, { nome: 'Maria' })],
        outras: [],
      },
    });
    const wrapper = montar();
    await flushPromises();

    expect(wrapper.text()).toContain(
      'AUTOMACAO_LIVRE.ENSAIO.QUANTOS_CONTATOS(1)'
    );
    expect(wrapper.find('[data-ensaio-passos]').text()).toContain(
      'AUTOMACAO_LIVRE.ENSAIO.NO_CONTATO(Maria)'
    );
  });

  it('receita com problema mostra as frases da API', async () => {
    AutomacoesAPI.ensaiar.mockRejectedValueOnce({
      response: { data: { error: 'Corrija', problemas: ['Passo m1: x'] } },
    });
    const wrapper = montar();
    await flushPromises();

    expect(wrapper.find('[data-erro]').text()).toContain('Corrija');
    expect(wrapper.find('[data-erro] li').text()).toBe('Passo m1: x');
  });

  it('fechar avisa o editor', async () => {
    AutomacoesAPI.ensaiar.mockResolvedValueOnce({
      data: { conversas: [], outras: [] },
    });
    const wrapper = montar();
    await flushPromises();
    await wrapper.find('[data-fechar-ensaio]').trigger('click');

    expect(wrapper.emitted('fechar')).toHaveLength(1);
  });
});

describe('linhasDoEnsaio', () => {
  const fraseDe = id => `frase ${id}`;

  it('o "se" diz o que vale hoje', () => {
    const [linha] = linhasDoEnsaio(
      [{ id: 's1', tipo: 'se', faria: 'se', dados: { ramo: 'senao' } }],
      fraseDe,
      t
    );

    expect(linha).toMatchObject({
      texto: 'frase s1',
      destaque: 'AUTOMACAO_LIVRE.ENSAIO.HOJE_NAO',
    });
  });

  it('a mensagem diz qual modelo sai com a janela fechada; o de propaganda avisa o custo', () => {
    const no = propaganda => ({
      id: 'm1',
      tipo: 'mensagem',
      faria: 'mensagem',
      dados: { texto: 'Oi', modelo: 'pre_black', propaganda },
    });

    expect(linhasDoEnsaio([no()], fraseDe, t)[0].destaque).toBe(
      'AUTOMACAO_LIVRE.ENSAIO.MODELO_FORA_DA_JANELA(pre_black)'
    );
    expect(linhasDoEnsaio([no(true)], fraseDe, t)[0].destaque).toBe(
      'AUTOMACAO_LIVRE.ENSAIO.MODELO_PROPAGANDA_FORA_DA_JANELA(pre_black)'
    );
  });

  // #2631: o card sem conversa e sem a caixa da conversa nova: a mensagem e a
  // agente pulam com a mesma frase. Com a caixa, a mensagem diz onde abriria.
  it('card sem conversa: pula com uma frase só; com a caixa, diz onde abre', () => {
    const linhas = linhasDoEnsaio(
      [
        { id: 'm1', tipo: 'mensagem', faria: 'sem_conversa', dados: {} },
        { id: 'i1', tipo: 'ia_assumir', faria: 'sem_conversa', dados: {} },
        {
          id: 'm2',
          tipo: 'mensagem',
          faria: 'mensagem',
          dados: { texto: 'Oi', conversa_nova: 'WhatsApp' },
        },
      ],
      fraseDe,
      t
    );

    expect(linhas.map(linha => linha.aviso)).toEqual([
      'AUTOMACAO_LIVRE.ENSAIO.SEM_CONVERSA',
      'AUTOMACAO_LIVRE.ENSAIO.SEM_CONVERSA',
      undefined,
    ]);
    expect(linhas[2]).toMatchObject({
      balao: 'Oi',
      destaque: 'AUTOMACAO_LIVRE.ENSAIO.ABRIRIA_CONVERSA(WhatsApp)',
    });
  });

  it('o "esperar até" abre os dois caminhos, cada um um nível adentro', () => {
    const linhas = linhasDoEnsaio(
      [
        {
          id: 'a1',
          tipo: 'esperar_ate',
          faria: 'esperar_ate',
          dados: {},
          ramos: [
            {
              chave: 'chegou',
              passos: [{ id: 'r1', tipo: 'parar', faria: 'parar' }],
            },
            {
              chave: 'se_vencer',
              passos: [{ id: 'v1', tipo: 'parar', faria: 'parar' }],
            },
          ],
        },
      ],
      fraseDe,
      t
    );

    expect(linhas.map(linha => [linha.nivel, linha.texto])).toEqual([
      [0, 'frase a1'],
      [1, 'AUTOMACAO_LIVRE.ENSAIO.SE_CHEGAR'],
      [2, 'frase r1'],
      [1, 'AUTOMACAO_LIVRE.ENSAIO.SE_VENCER'],
      [2, 'frase v1'],
    ]);
  });

  it('sem a mensagem automática, avisa que não sairia', () => {
    const [linha] = linhasDoEnsaio(
      [{ id: 'm1', tipo: 'mensagem', faria: 'mensagens_desligadas' }],
      fraseDe,
      t
    );

    expect(linha.aviso).toBe('AUTOMACAO_LIVRE.ENSAIO.NAO_SAIRIA');
    expect(linha.balao).toBeUndefined();
  });

  it('o e-mail mostra só o assunto montado, a caixa e o texto no balão', () => {
    const [linha] = linhasDoEnsaio(
      [
        {
          id: 'e1',
          tipo: 'email',
          faria: 'email',
          dados: { assunto: 'Oi, Carla', caixa: 'Atendimento', texto: 'Saiu.' },
        },
      ],
      fraseDe,
      t
    );

    expect(linha).toMatchObject({
      texto: 'AUTOMACAO_LIVRE.FRASES.EMAIL(Oi, Carla)',
      destaque: 'AUTOMACAO_LIVRE.ENSAIO.EMAIL(Atendimento)',
      balao: 'Saiu.',
    });
  });

  // #2604: quem liga a automação não pode escrever ali: o motor pausaria.
  it('o passo que pausaria diz quem liga, sem balão', () => {
    const [linha] = linhasDoEnsaio(
      [
        {
          id: 'm1',
          tipo: 'mensagem',
          faria: 'pausaria',
          dados: { motivo: 'quem_ligou_sem_acesso', quem: 'Bia' },
        },
      ],
      fraseDe,
      t
    );

    expect(linha.aviso).toBe('AUTOMACAO_LIVRE.ENSAIO.PAUSARIA(Bia)');
    expect(linha.balao).toBeUndefined();
  });

  // #2604: quem ligou não pode mais gerenciar automações: pausaria já no
  // primeiro passo, seja ele qual for, com a frase de quem liga.
  it('o passo que pausaria por quem ligou diz que ele não gerencia mais', () => {
    const [linha] = linhasDoEnsaio(
      [
        {
          id: 'x1',
          tipo: 'acao',
          faria: 'pausaria',
          dados: { motivo: 'quem_ligou_sem_permissao', quem: 'Bia' },
        },
      ],
      fraseDe,
      t
    );

    expect(linha.aviso).toBe('AUTOMACAO_LIVRE.ENSAIO.PAUSARIA_QUEM_LIGA(Bia)');
  });

  // #2609: a janela fechada sem modelo que saia: pararia aqui, com o motivo.
  it('o passo que pararia diz o motivo do motor, sem balão', () => {
    const [janela, tweet] = linhasDoEnsaio(
      [
        {
          id: 'm1',
          tipo: 'mensagem',
          faria: 'pararia',
          dados: { motivo: 'modelo_nao_aprovado' },
        },
        { id: 'm2', tipo: 'mensagem', faria: 'canal_sem_resposta', dados: {} },
      ],
      fraseDe,
      t
    );

    expect(janela.aviso).toBe(
      'AUTOMACAO_LIVRE.ENSAIO.PARARIA.MODELO_NAO_APROVADO'
    );
    expect(janela.balao).toBeUndefined();
    expect(tweet.aviso).toBe('AUTOMACAO_LIVRE.ENSAIO.CANAL_SEM_RESPOSTA');
  });

  // G60: a página de reserva do gatilho fora do ar; G43: o número novo já é
  // de outro contato. Nos dois o passo pula, como no motor, e o caminho segue.
  it.each([
    ['agenda_de_reserva_indisponivel', 'AGENDA_DE_RESERVA_INDISPONIVEL'],
    ['numero_de_outro_contato', 'NUMERO_DE_OUTRO_CONTATO'],
  ])('a mensagem que pularia (%s) diz o porquê, sem balão', (faria, chave) => {
    const [linha] = linhasDoEnsaio(
      [{ id: 'm1', tipo: 'mensagem', faria, dados: {} }],
      fraseDe,
      t
    );

    expect(linha.aviso).toBe(`AUTOMACAO_LIVRE.ENSAIO.${chave}`);
    expect(linha.balao).toBeUndefined();
  });

  // Com a janela fechada, o modelo sai no lugar do texto, que nem é lido.
  it('o texto vazio com o modelo que sai mostra só o modelo, sem balão', () => {
    const [linha] = linhasDoEnsaio(
      [
        {
          id: 'm1',
          tipo: 'mensagem',
          faria: 'mensagem',
          dados: { modelo: 'retorno' },
        },
      ],
      fraseDe,
      t
    );

    expect(linha.balao).toBeUndefined();
    expect(linha.destaque).toBe(
      'AUTOMACAO_LIVRE.ENSAIO.MODELO_FORA_DA_JANELA(retorno)'
    );
  });

  // #2502: o rodízio diz entre quem seria; se não passaria, o porquê.
  it.each([
    [{}, { destaque: 'AUTOMACAO_LIVRE.ENSAIO.RODIZIO_CAIXA' }],
    [
      { time: 'Vendas' },
      { destaque: 'AUTOMACAO_LIVRE.ENSAIO.RODIZIO_TIME(Vendas)' },
    ],
  ])('o rodízio com %o diz entre quem passaria', (dados, esperado) => {
    const [linha] = linhasDoEnsaio(
      [{ id: 'r1', tipo: 'rodizio', faria: 'rodizio', dados }],
      fraseDe,
      t
    );

    expect(linha).toMatchObject(esperado);
  });

  it.each([
    ['conversa_ja_atribuida', 'CONVERSA_JA_ATRIBUIDA'],
    ['entrega_cuidando', 'ENTREGA_CUIDANDO'],
  ])('o rodízio que não passaria (%s) diz o porquê', (faria, chave) => {
    const [linha] = linhasDoEnsaio(
      [{ id: 'r1', tipo: 'rodizio', faria }],
      fraseDe,
      t
    );

    expect(linha.aviso).toBe(`AUTOMACAO_LIVRE.ENSAIO.NAO_RODARIA.${chave}`);
  });

  // #2523: o aviso só para o responsável, na conversa sem responsável.
  it('o aviso sem responsável diz que ninguém seria avisado', () => {
    const [linha] = linhasDoEnsaio(
      [{ id: 'a1', tipo: 'avisar', faria: 'sem_responsavel' }],
      fraseDe,
      t
    );

    expect(linha.aviso).toBe('AUTOMACAO_LIVRE.ENSAIO.SEM_RESPONSAVEL');
    expect(linha.balao).toBeUndefined();
  });

  // #2552: com a reserva, o aviso diz por que iria para a caixa.
  it.each([
    ['sem_responsavel', 'AUTOMACAO_LIVRE.ENSAIO.IRIA_PARA_CAIXA'],
    ['responsavel_fora', 'AUTOMACAO_LIVRE.ENSAIO.IRIA_PARA_CAIXA_FORA'],
  ])(
    'o aviso com a reserva (%s) mostra o texto e diz que iria para a caixa',
    (reserva, destaque) => {
      const [linha] = linhasDoEnsaio(
        [
          {
            id: 'a1',
            tipo: 'avisar',
            faria: 'avisar',
            dados: { texto: 'Chegou reclamação', reserva },
          },
        ],
        fraseDe,
        t
      );

      expect(linha.balao).toBe('Chegou reclamação');
      expect(linha.destaque).toBe(destaque);
    }
  );

  it('a caixa sem ninguém que pudesse ser avisado diz que ninguém seria avisado', () => {
    const [linha] = linhasDoEnsaio(
      [{ id: 'a1', tipo: 'avisar', faria: 'caixa_sem_ninguem' }],
      fraseDe,
      t
    );

    expect(linha.aviso).toBe('AUTOMACAO_LIVRE.ENSAIO.CAIXA_SEM_NINGUEM');
    expect(linha.balao).toBeUndefined();
  });

  it('o "decidir" rotula cada caminho e o "nenhum"', () => {
    const linhas = linhasDoEnsaio(
      [
        {
          id: 'd1',
          tipo: 'decidir',
          faria: 'decidir',
          ramos: [
            { chave: 'cotacao', nome: 'Cotação', passos: [] },
            { chave: 'nenhum', passos: [] },
          ],
        },
      ],
      fraseDe,
      t
    );

    expect(linhas.filter(linha => linha.caminho).map(l => l.texto)).toEqual([
      'AUTOMACAO_LIVRE.ENSAIO.SE_CAMINHO(Cotação)',
      'AUTOMACAO_LIVRE.ENSAIO.SE_NENHUM',
    ]);
  });

  // #2500 — extrair, escrever e resumir dizem para onde iria o que a IA
  // fizesse; nada vem da IA. Lugar que o painel não conhece mostra só o campo.
  it.each([
    [
      'extrair',
      {
        campos: [
          { chave: 'placa', destino: 'conversa.placa' },
          { chave: 'cpf', destino: 'contato.cpf' },
          { chave: 'empresa', destino: 'empresa.nome' },
          { chave: 'etapa', destino: 'card.atributos.etapa' },
          { chave: 'sem_destino', destino: '' },
        ],
      },
      'AUTOMACAO_LIVRE.ENSAIO.FARIA.IA_EXTRAIR(AUTOMACAO_LIVRE.ENSAIO.FARIA.ONDE.CONVERSA(placa); AUTOMACAO_LIVRE.ENSAIO.FARIA.ONDE.CONTATO(cpf); AUTOMACAO_LIVRE.ENSAIO.FARIA.ONDE.EMPRESA(empresa); etapa; sem_destino)',
    ],
    [
      'escrever',
      { destino: 'mensagem' },
      'AUTOMACAO_LIVRE.ENSAIO.FARIA.IA_ESCREVER_MENSAGEM',
    ],
    [
      'escrever',
      { destino: 'sugestao' },
      'AUTOMACAO_LIVRE.ENSAIO.FARIA.IA_ESCREVER_SUGESTAO',
    ],
    [
      'resumir',
      { destino: 'nota' },
      'AUTOMACAO_LIVRE.ENSAIO.FARIA.IA_RESUMIR_NOTA',
    ],
    [
      'resumir',
      { destino: 'avisar' },
      'AUTOMACAO_LIVRE.ENSAIO.FARIA.IA_RESUMIR_AVISAR',
    ],
  ])('o "%s" diz o que a IA faria', (tipo, dados, destaque) => {
    const [linha] = linhasDoEnsaio(
      [{ id: 'i1', tipo, faria: `ia_${tipo}`, dados }],
      fraseDe,
      t
    );

    expect(linha).toMatchObject({ texto: 'frase i1', destaque });
  });

  // G15 — o "Passar para a agente de IA" diz para quem passaria; se não
  // passaria, o porquê, com o nome da agente. Nada chama os Agentes.
  it.each([
    [
      'ia_assumir',
      { agente: 'Área' },
      { destaque: 'AUTOMACAO_LIVRE.ENSAIO.IA_ASSUMIR(Área)' },
    ],
    [
      'pessoa_atribuida',
      { agente: 'Área' },
      { aviso: 'AUTOMACAO_LIVRE.ENSAIO.NAO_PASSARIA.PESSOA_ATRIBUIDA(Área)' },
    ],
    [
      'sem_vinculo_na_caixa',
      { agente: 'Área' },
      {
        aviso: 'AUTOMACAO_LIVRE.ENSAIO.NAO_PASSARIA.SEM_VINCULO_NA_CAIXA(Área)',
      },
    ],
    [
      'agente_sumiu',
      {},
      { aviso: 'AUTOMACAO_LIVRE.ENSAIO.NAO_PASSARIA.AGENTE_SUMIU()' },
    ],
  ])('o "Passar para a agente" com "%s"', (faria, dados, esperado) => {
    const [linha] = linhasDoEnsaio(
      [{ id: 'g1', tipo: 'ia_assumir', faria, dados }],
      fraseDe,
      t
    );

    expect(linha).toMatchObject({ texto: 'frase g1', ...esperado });
  });

  // #2552: o resumo que sai pelo avisar, com a reserva, diz que iria para a caixa.
  it('o resumo com a reserva diz que avisaria e que iria para a caixa', () => {
    const [linha] = linhasDoEnsaio(
      [
        {
          id: 'i1',
          tipo: 'resumir',
          faria: 'ia_resumir',
          dados: { destino: 'avisar', reserva: 'sem_responsavel' },
        },
      ],
      fraseDe,
      t
    );

    expect(linha.destaque).toBe(
      'AUTOMACAO_LIVRE.ENSAIO.FARIA.IA_RESUMIR_AVISAR AUTOMACAO_LIVRE.ENSAIO.IRIA_PARA_CAIXA'
    );
    expect(linha.balao).toBeUndefined();
  });
});
