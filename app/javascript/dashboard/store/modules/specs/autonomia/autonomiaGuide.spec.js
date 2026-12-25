import { useAutonomiaGuideStore } from 'dashboard/store/modules/autonomiaGuide';

// #895 — anexos que vão com a mensagem e a mensagem de voz.
describe('autonomiaGuide store — anexos e voz', () => {
  const store = useAutonomiaGuideStore();

  beforeEach(() => {
    URL.revokeObjectURL = vi.fn();
  });

  afterEach(() => {
    store.reset();
  });

  const anexoPronto = (nome, opcoes) => {
    const id = store.addArquivo(nome, opcoes);
    store.marcarArquivo(id, 'pronto', `assinado-${nome}`);
    return id;
  };

  it('o envio leva os anexos prontos para o balão e os tira do campo', () => {
    anexoPronto('print.png', { tipo: 'imagem', previa: 'blob:print' });
    const subindo = store.addArquivo('lento.pdf');

    const mensagem = store.addUserMessage('Lê isso');

    expect(mensagem.anexos).toEqual([
      expect.objectContaining({
        nome: 'print.png',
        tipo: 'imagem',
        previa: 'blob:print',
      }),
    ]);
    expect(store.arquivosPendentes().map(item => item.id)).toEqual([subindo]);
  });

  it('os anexos enviados continuam indo ao Guia em toda pergunta', () => {
    anexoPronto('apolice.pdf');
    store.addUserMessage('Resume');
    store.addUserMessage('E o vencimento?');

    expect(store.arquivosProntos()).toEqual(['assinado-apolice.pdf']);
  });

  it('o que espera no campo só vai com a mensagem que o levar', () => {
    anexoPronto('logo.png');
    store.addUserMessage('Crie o contato da Rita', { semAnexos: true });
    expect(store.arquivosProntos()).toEqual([]);

    store.addUserMessage('Usa este logo');
    expect(store.arquivosProntos()).toEqual(['assinado-logo.png']);
  });

  it('só anexos: o balão fica sem texto, o histórico leva a frase padrão', () => {
    anexoPronto('a.pdf');

    const mensagem = store.addUserMessage('Veja o que enviei.', { texto: '' });

    expect(mensagem.texto).toBe('');
    expect(store.toHistory()).toEqual([
      { role: 'user', content: 'Veja o que enviei.' },
    ]);
  });

  it('a voz entra no histórico só depois de virar texto', () => {
    const audio = new Blob(['ogg'], { type: 'audio/ogg' });
    const mensagem = store.addUserMessage('', {
      voz: { audio, url: 'blob:voz', duracao: 3 },
    });

    expect(mensagem.voz).toEqual(
      expect.objectContaining({ estado: 'transcrevendo', duracao: 3 })
    );
    expect(store.toHistory()).toEqual([]);

    store.marcarVoz(mensagem.id, 'pronta', { texto: 'quantos leads' });

    expect(store.toHistory()).toEqual([
      { role: 'user', content: 'quantos leads' },
    ]);
    expect(store.messages[0].voz.texto).toBe('quantos leads');
  });

  it('a falha da transcrição fica escrita na mensagem', () => {
    const mensagem = store.addUserMessage('', {
      voz: { audio: new Blob(), url: 'blob:voz', duracao: 1 },
    });

    store.marcarVoz(mensagem.id, 'erro', { erro: 'Não entendi.' });

    expect(store.messages[0].voz).toEqual(
      expect.objectContaining({ estado: 'erro', erro: 'Não entendi.' })
    );
    expect(store.toHistory()).toEqual([]);
  });

  it('marcarVoz devolve false quando a mensagem sumiu', () => {
    expect(store.marcarVoz(999, 'pronta', { texto: 'x' })).toBe(false);
  });

  it('nova conversa solta o áudio e as miniaturas da memória', () => {
    anexoPronto('print.png', { tipo: 'imagem', previa: 'blob:print' });
    store.addUserMessage('olha');
    store.addUserMessage('', {
      voz: { audio: new Blob(), url: 'blob:voz', duracao: 1 },
    });

    store.reset();

    expect(URL.revokeObjectURL).toHaveBeenCalledTimes(2);
    expect(URL.revokeObjectURL).toHaveBeenCalledWith('blob:print');
    expect(URL.revokeObjectURL).toHaveBeenCalledWith('blob:voz');
  });

  it('remover uma foto do campo solta a miniatura', () => {
    const id = store.addArquivo('print.png', {
      tipo: 'imagem',
      previa: 'blob:print',
    });

    store.removeArquivo(id);

    expect(URL.revokeObjectURL).toHaveBeenCalledWith('blob:print');
    expect(store.arquivos).toHaveLength(0);
  });
});

// #861 — a conversa guardada no servidor volta para a tela.
describe('autonomiaGuide store — conversa guardada', () => {
  const store = useAutonomiaGuideStore();
  const ACAO_RETIDA = {
    nome: 'criar_funil',
    dados: { nome: 'Vendas' },
    descricao: { frase: 'Vou criar o funil Vendas.' },
  };
  const avisos = { retido: 'RETIDO', falhou: 'FALHOU' };

  const turno = (extra = {}) => ({
    pedido_id: 'p1',
    pergunta: 'quantos funis?',
    anexos: [],
    status: 'done',
    resposta: 'São 3.',
    navegacoes: [],
    artigos: [],
    acao: null,
    acao_estado: null,
    acao_resultado: null,
    execucao: null,
    ...extra,
  });

  beforeEach(() => {
    URL.revokeObjectURL = vi.fn();
  });

  afterEach(() => {
    store.reset();
  });

  it('transforma cada turno na pergunta e na resposta, com a conversa', () => {
    const pendente = store.hidratar(
      {
        id: 9,
        turnos: [
          turno(),
          turno({ pedido_id: 'p2', pergunta: 'e quais?', resposta: 'Vendas.' }),
        ],
      },
      avisos
    );

    expect(pendente).toBeNull();
    expect(store.conversaAtual()).toBe(9);
    expect(
      store.messages.map(m => [m.message_type, m.message.content])
    ).toEqual([
      ['user', 'quantos funis?'],
      ['assistant', 'São 3.'],
      ['user', 'e quais?'],
      ['assistant', 'Vendas.'],
    ]);
    expect(store.messages[1].pedidoId).toBe('p1');
  });

  // #4082 — a leitura em lote terminou e o Guia respondeu sozinho.
  it('a resposta que ninguém perguntou entra sem balão vazio, e espera se ainda não veio', () => {
    const semPergunta = extra =>
      turno({ pedido_id: 'fim', pergunta: '', ...extra });
    const textos = () => store.messages.map(m => m.message.content);

    store.hidratar(
      { id: 9, turnos: [turno(), semPergunta({ resposta: 'É o preço.' })] },
      avisos
    );
    expect(textos()).toEqual(['quantos funis?', 'São 3.', 'É o preço.']);

    const pendente = store.hidratar(
      {
        id: 9,
        turnos: [turno(), semPergunta({ status: 'pending', resposta: null })],
      },
      avisos
    );
    expect(pendente).toBe('fim');
    expect(textos()).toEqual(['quantos funis?', 'São 3.']);
  });

  it('a resposta da leitura que falhou não repete a última coisa que a pessoa pediu', () => {
    store.hidratar(
      {
        id: 9,
        turnos: [
          turno({ pergunta: 'mova os cards' }),
          turno({
            pedido_id: 'fim',
            pergunta: '',
            status: 'failed',
            resposta: null,
          }),
        ],
      },
      { ...avisos, daLeitura: 'RESPONDA COM O QUE LEU' }
    );

    expect(store.messages.at(-1).repetir).toBe('RESPONDA COM O QUE LEU');
  });

  it('retida e falha mostram o aviso da tela, e a pendente volta para buscar', () => {
    const pendente = store.hidratar(
      {
        id: 1,
        turnos: [
          turno({ status: 'retido', resposta: null }),
          turno({
            pedido_id: 'p2',
            pergunta: 'e quantas caixas?',
            status: 'failed',
            resposta: null,
          }),
          turno({ pedido_id: 'p3', status: 'pending', resposta: null }),
        ],
      },
      avisos
    );

    expect(store.messages.map(m => m.message.content)).toEqual([
      'quantos funis?',
      'RETIDO',
      'e quantas caixas?',
      'FALHOU',
      'quantos funis?',
    ]);
    expect(pendente).toBe('p3');
  });

  // Entrega 2 — a mensagem do meio do trabalho volta onde estava: depois da
  // pergunta que o Guia estava fazendo e antes da resposta que a leu.
  it('a mensagem mandada no meio do trabalho volta antes da resposta que a leu', () => {
    store.hidratar(
      {
        id: 1,
        turnos: [
          turno({ pergunta: 'cria três etiquetas', resposta: 'Parei.' }),
          turno({
            pedido_id: 'p2',
            pergunta: 'pensei melhor, pare',
            status: 'junto',
            resposta: null,
            junto_de: 'p1',
          }),
        ],
      },
      avisos
    );

    expect(
      store.messages.map(m => [m.message_type, m.message.content])
    ).toEqual([
      ['user', 'cria três etiquetas'],
      ['user', 'pensei melhor, pare'],
      ['assistant', 'Parei.'],
    ]);
  });

  it('fora do ar volta escrito, e falha e retida guardam a pergunta para repetir', () => {
    store.hidratar(
      {
        id: 1,
        turnos: [
          turno({ status: 'failed', resposta: null, fora_do_ar: true }),
          turno({
            pedido_id: 'p2',
            pergunta: 'cria o funil Vendas',
            status: 'retido',
            resposta: null,
            acao: ACAO_RETIDA,
          }),
        ],
      },
      { ...avisos, indisponivel: 'FORA' }
    );

    expect(store.messages[1]).toEqual(
      expect.objectContaining({
        message: expect.objectContaining({ content: 'FORA' }),
        repetir: 'quantos funis?',
      })
    );
    expect(store.messages[3]).toEqual(
      expect.objectContaining({
        acao: ACAO_RETIDA,
        acaoEstado: 'aguardando',
        repetir: 'cria o funil Vendas',
      })
    );
  });

  // Conserto pós-deploy do #3144: o turno em que o Guia mexeu na conta volta
  // com o cartão e sem "Tentar de novo" — repetir faria tudo outra vez.
  it('falha e retida em que o Guia já fez algo voltam com o cartão, sem repetir', () => {
    const feito = { id: 9, passos: [{ acao: 'criar_contato', ok: true }] };
    store.hidratar(
      {
        id: 1,
        turnos: [
          turno({
            status: 'failed',
            resposta: null,
            fora_do_ar: true,
            execucao: feito,
          }),
          turno({
            pedido_id: 'p2',
            status: 'retido',
            resposta: null,
            execucao: feito,
          }),
        ],
      },
      { ...avisos, fezSemResposta: 'FIZ' }
    );

    expect(store.messages[1]).toEqual(
      expect.objectContaining({
        message: expect.objectContaining({ content: 'FIZ' }),
        execucao: feito,
        repetir: null,
      })
    );
    expect(store.messages[3]).toEqual(
      expect.objectContaining({
        message: expect.objectContaining({ content: 'FIZ' }),
        execucao: feito,
        repetir: null,
      })
    );
  });

  it('a resposta que chegou depois de mensagens novas fica antes delas', () => {
    store.addUserMessage('cria três etiquetas');
    const tardia = store.addUserMessage('e mais uma');
    store.marcarJunto(tardia.id, 'p2');

    store.addAssistantMessage({
      content: 'Criei as três.',
      antesDosPedidos: ['p2'],
    });

    expect(store.messages.map(m => m.message.content)).toEqual([
      'cria três etiquetas',
      'Criei as três.',
      'e mais uma',
    ]);
  });

  // Revisão do #3144: a pergunta seguinte (C) reabre depois das mensagens que
  // ela cobre (B), como aconteceu — e o "Tentar de novo" leva as duas.
  it('a pergunta seguinte volta depois das mensagens que ela cobre', () => {
    store.hidratar(
      {
        id: 1,
        turnos: [
          turno({ pergunta: 'cria três etiquetas', resposta: 'Criei.' }),
          turno({
            pedido_id: 'p2',
            pergunta: 'e mais uma',
            status: 'junto',
            resposta: null,
            junto_de: 'p3',
          }),
          turno({
            pedido_id: 'p3',
            pergunta: 'chama de Vendas',
            status: 'failed',
            resposta: null,
          }),
        ],
      },
      avisos
    );

    expect(store.messages.map(m => m.message.content)).toEqual([
      'cria três etiquetas',
      'Criei.',
      'e mais uma',
      'chama de Vendas',
      'FALHOU',
    ]);
    expect(store.messages[4].repetir).toBe('e mais uma\n\nchama de Vendas');
  });

  it('a junta cujo turno não está na conversa aparece sozinha', () => {
    store.hidratar(
      {
        id: 1,
        turnos: [
          turno({
            pedido_id: 'p2',
            pergunta: 'pare',
            status: 'junto',
            resposta: null,
            junto_de: 'p-antigo',
          }),
        ],
      },
      avisos
    );

    expect(store.messages.map(m => m.message.content)).toEqual(['pare']);
  });

  it('a mensagem marcada depois da resposta que devia ficar antes desce para depois dela', () => {
    store.addUserMessage('cria três etiquetas');
    const tardia = store.addUserMessage('e mais uma');
    store.addAssistantMessage({
      content: 'Criei as três.',
      antesDosPedidos: ['p2'],
    });

    store.marcarJunto(tardia.id, 'p2');

    expect(store.messages.map(m => m.message.content)).toEqual([
      'cria três etiquetas',
      'Criei as três.',
      'e mais uma',
    ]);
    expect(store.textoDosPedidos(['p2'])).toBe('e mais uma');
  });

  it('a falha desce com a mensagem dela, e não com a que virou a pergunta seguinte', () => {
    const primeira = store.addUserMessage('cria três etiquetas');
    store.addAssistantMessage({
      content: 'FALHOU',
      pedidoId: 'p1',
      repetir: 'cria três etiquetas',
      antesDosPedidos: ['p2'],
    });
    const seguinte = store.addUserMessage('e mais uma');
    store.marcarJunto(seguinte.id, 'p2');
    const conteudos = () => store.messages.map(m => m.message.content);

    store.levarFalhaAoFim(seguinte.id, 'p1');
    expect(conteudos()).toEqual([
      'cria três etiquetas',
      'FALHOU',
      'e mais uma',
    ]);

    store.levarFalhaAoFim(primeira.id, 'p1');
    expect(conteudos()).toEqual([
      'e mais uma',
      'cria três etiquetas',
      'FALHOU',
    ]);
  });

  it('o texto da pergunta seguinte segue a ordem do servidor', () => {
    const depois = store.addUserMessage('e as caixas?');
    const antes = store.addUserMessage('e as etiquetas?');
    store.marcarJunto(depois.id, 'p2');

    expect(store.textoDosPedidos([antes.idDoEnvio, 'p2'])).toBe(
      'e as etiquetas?\n\ne as caixas?'
    );
  });

  it('a ação sem desfazer volta aguardando, ou com o desfecho que teve', () => {
    const acao = {
      nome: 'DELETE inboxes/1',
      dados: {},
      descricao: { frase: 'Apagar.' },
    };
    store.hidratar(
      {
        id: 1,
        turnos: [
          turno({ acao }),
          turno({
            pedido_id: 'p2',
            acao,
            acao_estado: 'feita',
            acao_resultado: 'Pronto.',
          }),
        ],
      },
      avisos
    );

    expect(store.messages[1].acaoEstado).toBe('aguardando');
    expect(store.messages[3]).toEqual(
      expect.objectContaining({ acaoEstado: 'feita', acaoResultado: 'Pronto.' })
    );
  });

  it('a foto volta pelo nome, sem miniatura, e o que espera no campo fica', () => {
    const esperando = store.addArquivo('nova.pdf');
    store.hidratar(
      {
        id: 1,
        turnos: [turno({ anexos: [{ nome: 'print.png', tipo: 'imagem' }] })],
      },
      avisos
    );

    expect(store.messages[0].anexos).toEqual([
      expect.objectContaining({
        nome: 'print.png',
        tipo: 'imagem',
        previa: null,
      }),
    ]);
    expect(store.arquivosPendentes().map(item => item.id)).toEqual([esperando]);
  });

  // #3158 — o gráfico do relatório volta ao reabrir a conversa, nos três
  // desfechos: o número veio da ferramenta, não do modelo.
  it('os gráficos do turno voltam na resposta pronta, retida e com falha', () => {
    const graficos = [
      {
        id: '1',
        modo: 'serie',
        titulo: 'Conversas por dia',
        barras: [{ rotulo: '01/10', valor: 3 }],
      },
    ];
    store.hidratar(
      {
        id: 1,
        turnos: [
          turno({ graficos }),
          turno({ pedido_id: 'p2', status: 'retido', graficos }),
          turno({ pedido_id: 'p3', status: 'failed', graficos }),
          turno({ pedido_id: 'p4' }),
        ],
      },
      avisos
    );

    const respostas = store.messages.filter(
      m => m.message_type === 'assistant'
    );
    expect(respostas.slice(0, 3).map(m => m.graficos)).toEqual([
      graficos,
      graficos,
      graficos,
    ]);
    expect(respostas[3].graficos).toEqual([]);
  });

  // #3158 (B8b) — a revisão de conversas volta ao reabrir a conversa, nos três
  // desfechos: ela começou e gasta mesmo quando o turno não teve texto.
  it('a revisão do turno volta na resposta pronta, retida e com falha', () => {
    const revisao = { id: 3, status: 'rodando' };
    store.hidratar(
      {
        id: 1,
        turnos: [
          turno({ revisao }),
          turno({ pedido_id: 'p2', status: 'retido', revisao }),
          turno({ pedido_id: 'p3', status: 'failed', revisao }),
          turno({ pedido_id: 'p4' }),
        ],
      },
      avisos
    );

    const respostas = store.messages.filter(
      m => m.message_type === 'assistant'
    );
    expect(respostas.map(m => m.revisao)).toEqual([
      revisao,
      revisao,
      revisao,
      null,
    ]);
  });

  // #3158 (B8b) — repetir o turno que começou uma revisão começaria outra,
  // paga.
  it('falha e retida que começaram uma revisão não oferecem repetir', () => {
    const revisao = { id: 3, status: 'rodando' };
    store.hidratar(
      {
        id: 1,
        turnos: [
          turno({ pedido_id: 'p2', status: 'retido', revisao }),
          turno({ pedido_id: 'p3', status: 'failed', revisao }),
        ],
      },
      { ...avisos, fezSemResposta: 'FIZ' }
    );

    const respostas = store.messages.filter(
      m => m.message_type === 'assistant'
    );
    expect(respostas.map(m => [m.repetir, m.message.content])).toEqual([
      [null, 'FIZ'],
      [null, 'FIZ'],
    ]);
  });

  // #936 — repetir planejaria a mesma tarefa longa outra vez.
  it('falha e retida que planejaram uma tarefa longa mostram o cartão e não oferecem repetir', () => {
    const tarefa = { id: 7, status: 'amostra_pronta' };
    store.hidratar(
      {
        id: 1,
        turnos: [
          turno({ pedido_id: 'p2', status: 'retido', tarefa }),
          turno({ pedido_id: 'p3', status: 'failed', tarefa }),
        ],
      },
      { ...avisos, fezSemResposta: 'FIZ' }
    );

    const respostas = store.messages.filter(
      m => m.message_type === 'assistant'
    );
    expect(
      respostas.map(m => [m.repetir, m.message.content, m.tarefa])
    ).toEqual([
      [null, 'FIZ', tarefa],
      [null, 'FIZ', tarefa],
    ]);
  });

  describe('a pergunta que falhou e foi repetida', () => {
    const textos = () => store.messages.map(m => m.message.content);
    const daConversa = turnos => ({ id: 7, turnos });
    const ida = (pedidoId, status, extras = {}) =>
      turno({
        pedido_id: pedidoId,
        status,
        resposta: status === 'done' ? 'São 3.' : null,
        ...extras,
      });

    it('volta uma vez só, com a resposta da repetição', () => {
      store.hidratar(
        daConversa([ida('a', 'failed'), ida('b', 'done')]),
        avisos
      );
      expect(textos()).toEqual(['quantos funis?', 'São 3.']);
    });

    it('a repetição ainda sem resposta também volta uma vez, e segue sendo buscada', () => {
      const pendente = store.hidratar(
        daConversa([ida('a', 'failed'), ida('b', 'pending')]),
        avisos
      );
      expect(textos()).toEqual(['quantos funis?']);
      expect(pendente).toBe('b');
    });

    it('duas fotos sem legenda: a que falhou continua na conversa', () => {
      const foto = nome => ({
        pergunta: 'Veja o que enviei.',
        anexos: [{ nome, tipo: 'imagem' }],
      });
      store.hidratar(
        daConversa([
          ida('a', 'failed', foto('antes.jpg')),
          ida('b', 'done', foto('depois.jpg')),
        ]),
        avisos
      );
      expect(
        store.messages.flatMap(m => (m.anexos || []).map(item => item.nome))
      ).toEqual(['antes.jpg', 'depois.jpg']);
    });

    it('a que foi respondida e a que já teve a ação feita continuam lá', () => {
      store.hidratar(
        daConversa([
          ida('a', 'done'),
          ida('b', 'retido', { acao: ACAO_RETIDA, acao_estado: 'feita' }),
          ida('c', 'done'),
        ]),
        avisos
      );
      expect(
        store.messages.filter(m => m.message_type === 'user')
      ).toHaveLength(3);
    });

    it('as mensagens lidas juntas viram uma, com os arquivos, o áudio e a fala de todas', () => {
      const anexo = store.addArquivo('logo.png', { tipo: 'imagem' });
      store.marcarArquivo(anexo, 'pronto', 'assinado');
      store.addUserMessage('usa este logo');
      const voz = store.addUserMessage('', {
        voz: { audio: {}, url: 'blob:voz', duracao: 2 },
      });
      store.marcarVoz(voz.id, 'pronta', { texto: 'e muda a cor' });
      const naoEnviada = store.addUserMessage('outra coisa');
      store.marcarNaoEnviada(naoEnviada.id);
      const falha = store.addAssistantMessage({
        content: 'falhou',
        repetir: 'usa este logo\n\ne muda a cor',
      });
      const registro = store.repetirPergunta(falha.id);

      expect(registro.message.content).toBe('usa este logo\n\ne muda a cor');
      expect(registro.texto).toBe('usa este logo');
      expect(registro.voz).toMatchObject({
        url: 'blob:voz',
        texto: 'e muda a cor',
      });
      expect(registro.anexos.map(item => item.nome)).toEqual(['logo.png']);
      expect(store.arquivosDaMensagem(registro.id)).toHaveLength(1);
      expect(textos()).toEqual(['outra coisa', registro.message.content]);
    });

    it('a mensagem que não está na tela não é inventada', () => {
      const falha = store.addAssistantMessage({
        content: 'falhou',
        repetir: 'quantos funis?',
      });
      expect(store.repetirPergunta(falha.id)).toBeNull();
      expect(textos()).toEqual(['falhou']);
    });
  });

  it('"Nova conversa" esquece a conversa guardada', () => {
    store.hidratar({ id: 4, turnos: [turno()] }, avisos);

    store.reset();

    expect(store.conversaAtual()).toBeNull();
    expect(store.messages).toHaveLength(0);
  });

  // lote10 — a pergunta pendente (#859) é da conversa que estava na tela: abrir
  // outra conversa guardada não deixa a resposta velha entrar nela.
  it('abrir outra conversa solta a pergunta que esperava resposta', () => {
    const chave = store.abrirPendente(1, 'painel');
    store.registrarPedidoPendente(chave, 'p0');

    store.hidratar({ id: 4, turnos: [turno()] }, avisos);

    expect(store.pendente()).toBeNull();
    expect(store.pendenteAtivo(chave)).toBe(false);
  });

  // #4085 — várias ações no mesmo pedido: uma de cada vez.
  describe('fila de ações', () => {
    const acao = (posicao, proximas) => ({
      ...ACAO_RETIDA,
      descricao: { frase: `ação ${posicao}` },
      fila: { posicao, total: 3, ...(proximas && { proximas }) },
    });
    const proximas = [
      { pedido_id: 'p2', ...acao(2) },
      { pedido_id: 'p3', ...acao(3) },
    ];
    const naTela = () =>
      store.messages
        .filter(m => m.acao)
        .map(m => [m.pedidoId, m.acao.descricao.frase, m.acaoEstado]);

    it.each(['feita', 'falhou', 'sem_certeza', 'cancelada'])(
      'respondida como %s, a próxima entra logo abaixo',
      estado => {
        store.addAssistantMessage({
          content: 'Confira.',
          acao: acao(1, proximas),
          pedidoId: 'p1',
        });
        store.addUserMessage('e os funis?');
        const primeira = store.messages[0];

        store.marcarAcao(primeira.id, estado);

        expect(naTela()).toEqual([
          ['p1', 'ação 1', estado],
          ['p2', 'ação 2', 'aguardando'],
        ]);
        expect(store.messages.at(-1).message.content).toBe('e os funis?');

        store.marcarAcao(store.messages[1].id, 'feita');
        expect(naTela()).toHaveLength(3);
      }
    );

    // #4085 — a pessoa respondeu escrevendo ou falando.
    it('a respondida na conversa para de perguntar, e a próxima entra', () => {
      store.addAssistantMessage({
        content: 'Confira.',
        acao: acao(1, proximas),
        pedidoId: 'p1',
      });

      store.pararDePerguntar(['p1']);

      expect(store.messages[0].acao.respondida).toBe(true);
      expect(naTela()).toEqual([
        ['p1', 'ação 1', 'cancelada'],
        ['p2', 'ação 2', 'aguardando'],
      ]);
      expect(store.messages[1].acao.respondida).toBeUndefined();
    });

    it('a que ainda esperava a vez sai da fila, e a da vez continua', () => {
      store.addAssistantMessage({
        content: 'Confira.',
        acao: acao(1, proximas),
        pedidoId: 'p1',
      });

      store.pararDePerguntar(['p2']);
      expect(naTela()).toEqual([['p1', 'ação 1', 'aguardando']]);

      store.marcarAcao(store.messages[0].id, 'feita');
      expect(naTela().at(-1)).toEqual(['p3', 'ação 3', 'aguardando']);
    });

    it('respondida com o toque a caminho: vale o desfecho do toque', () => {
      store.addAssistantMessage({
        content: 'Confira.',
        acao: acao(1, proximas),
        pedidoId: 'p1',
      });
      const [primeira] = store.messages;
      store.marcarAcao(primeira.id, 'executando');

      store.pararDePerguntar(['p1']);
      expect(naTela()).toEqual([['p1', 'ação 1', 'executando']]);

      store.marcarAcao(primeira.id, 'cancelada');
      expect(naTela().at(-1)).toEqual(['p2', 'ação 2', 'aguardando']);
    });

    it.each(['executando', 'aguardando'])('%s não chama a próxima', estado => {
      store.addAssistantMessage({
        content: 'Confira.',
        acao: acao(1, proximas),
      });

      store.marcarAcao(store.messages[0].id, estado);

      expect(naTela()).toHaveLength(1);
    });

    it('mudar de resposta não traz a mesma de novo', () => {
      store.addAssistantMessage({
        content: 'Confira.',
        acao: acao(1, proximas),
      });
      const [primeira] = store.messages;

      store.marcarAcao(primeira.id, 'sem_certeza');
      store.marcarAcao(primeira.id, 'feita');

      expect(naTela()).toHaveLength(2);
    });

    it('a que volta a perguntar recolhe a próxima, que aparece de novo depois', () => {
      store.addAssistantMessage({
        content: 'Confira.',
        acao: acao(1, proximas),
        pedidoId: 'p1',
      });
      const [primeira] = store.messages;

      store.marcarAcao(primeira.id, 'sem_certeza');
      store.marcarAcao(primeira.id, 'aguardando');
      expect(naTela()).toEqual([['p1', 'ação 1', 'aguardando']]);

      store.marcarAcao(primeira.id, 'sem_certeza');
      store.marcarAcao(store.messages[1].id, 'feita');
      store.marcarAcao(primeira.id, 'aguardando');
      expect(naTela()).toEqual([
        ['p1', 'ação 1', 'aguardando'],
        ['p2', 'ação 2', 'feita'],
      ]);

      store.marcarAcao(primeira.id, 'feita');
      expect(naTela()).toHaveLength(3);
      expect(naTela()).toContainEqual(['p3', 'ação 3', 'aguardando']);
    });

    it('com uma anterior esperando a resposta, a que termina não traz a próxima', () => {
      store.addAssistantMessage({
        content: 'Confira.',
        acao: acao(1, proximas),
        pedidoId: 'p1',
      });
      const [primeira] = store.messages;
      store.marcarAcao(primeira.id, 'sem_certeza');
      const segunda = store.messages[1];
      store.marcarAcao(segunda.id, 'executando');
      store.marcarAcao(primeira.id, 'aguardando');

      store.marcarAcao(segunda.id, 'feita');
      expect(naTela()).toEqual([
        ['p1', 'ação 1', 'aguardando'],
        ['p2', 'ação 2', 'feita'],
      ]);

      store.marcarAcao(primeira.id, 'feita');
      expect(naTela()).toHaveLength(3);
      expect(naTela()).toContainEqual(['p3', 'ação 3', 'aguardando']);
    });

    it('se as duas voltam a perguntar, fica só a primeira, e nenhuma se perde', () => {
      store.addAssistantMessage({
        content: 'Confira.',
        acao: acao(1, proximas),
        pedidoId: 'p1',
      });
      const [primeira] = store.messages;
      store.marcarAcao(primeira.id, 'sem_certeza');
      store.marcarAcao(store.messages[1].id, 'executando');
      store.marcarAcao(primeira.id, 'aguardando');
      store.marcarAcao(store.messages[1].id, 'aguardando');
      expect(naTela()).toEqual([['p1', 'ação 1', 'aguardando']]);

      store.marcarAcao(primeira.id, 'feita');
      store.marcarAcao(store.messages[1].id, 'feita');
      expect(naTela()).toEqual([
        ['p1', 'ação 1', 'feita'],
        ['p2', 'ação 2', 'feita'],
        ['p3', 'ação 3', 'aguardando'],
      ]);
    });

    it('a do meio que volta para a fila aparece no lugar dela, depois da primeira', () => {
      store.addAssistantMessage({
        content: 'Confira.',
        acao: acao(1, [...proximas, { pedido_id: 'p4', ...acao(4) }]),
        pedidoId: 'p1',
      });
      const [primeira] = store.messages;
      store.marcarAcao(primeira.id, 'sem_certeza');
      store.marcarAcao(store.messages[1].id, 'sem_certeza');
      store.marcarAcao(store.messages[2].id, 'executando');
      store.marcarAcao(store.messages[1].id, 'aguardando');
      store.marcarAcao(primeira.id, 'aguardando');
      store.marcarAcao(store.messages[1].id, 'feita');
      expect(naTela()).toEqual([
        ['p1', 'ação 1', 'aguardando'],
        ['p3', 'ação 3', 'feita'],
      ]);

      store.marcarAcao(primeira.id, 'feita');
      store.marcarAcao(store.messages[1].id, 'feita');
      expect(naTela()).toEqual([
        ['p1', 'ação 1', 'feita'],
        ['p2', 'ação 2', 'feita'],
        ['p3', 'ação 3', 'feita'],
        ['p4', 'ação 4', 'aguardando'],
      ]);
    });

    it('com as duas em conferência, a próxima espera o desfecho da segunda', () => {
      store.hidratar(
        {
          id: 9,
          turnos: [
            turno({ acao: acao(1), acao_estado: 'sem_certeza' }),
            turno({
              pedido_id: 'p2',
              pergunta: '',
              resposta: '',
              acao: acao(2, proximas.slice(1)),
              acao_estado: 'comecou',
            }),
          ],
        },
        avisos
      );
      const [primeira, segunda] = store.messages.filter(m => m.acao);
      store.marcarAcao(primeira.id, 'executando');
      store.marcarAcao(segunda.id, 'executando');

      store.marcarAcao(primeira.id, 'feita');
      expect(naTela()).toHaveLength(2);

      store.marcarAcao(segunda.id, 'feita');
      expect(naTela().at(-1)).toEqual(['p3', 'ação 3', 'aguardando']);
    });

    it('com a primeira sendo feita, a segunda já respondida não traz a próxima', () => {
      store.hidratar(
        {
          id: 9,
          turnos: [
            turno({ acao: acao(1) }),
            turno({
              pedido_id: 'p2',
              pergunta: '',
              resposta: '',
              acao: acao(2, proximas.slice(1)),
              acao_estado: 'cancelada',
            }),
          ],
        },
        avisos
      );
      const primeira = store.messages.find(m => m.acao);

      store.marcarAcao(primeira.id, 'executando');
      expect(naTela()).toHaveLength(2);

      store.marcarAcao(primeira.id, 'feita');
      expect(naTela().at(-1)).toEqual(['p3', 'ação 3', 'aguardando']);
    });

    it('também na conversa reaberta, sem mexer na ação de outra pergunta', () => {
      store.hidratar(
        {
          id: 9,
          turnos: [
            turno({ acao: acao(1), acao_estado: 'sem_certeza' }),
            turno({
              pedido_id: 'p2',
              pergunta: '',
              resposta: '',
              acao: acao(2, proximas.slice(1)),
            }),
            turno({ pedido_id: 'p9', acao: { ...acao(1), fila: undefined } }),
          ],
        },
        avisos
      );
      const primeira = store.messages.find(m => m.acao);

      store.marcarAcao(primeira.id, 'aguardando');
      expect(naTela().map(([pedido]) => pedido)).not.toContain('p2');
      expect(naTela().at(-1)[0]).toBe('p9');

      store.marcarAcao(primeira.id, 'feita');
      expect(naTela()[1]).toEqual(['p2', 'ação 2', 'aguardando']);
    });

    it('a conversa reaberta volta para a que falta, sem fala da pessoa', () => {
      store.hidratar(
        {
          id: 9,
          turnos: [
            turno({ acao: acao(1), acao_estado: 'cancelada' }),
            turno({
              pedido_id: 'p2',
              pergunta: '',
              resposta: '',
              acao: acao(2, proximas.slice(1)),
            }),
          ],
        },
        avisos
      );

      expect(store.messages.map(m => m.message_type)).toEqual([
        'user',
        'assistant',
        'assistant',
      ]);
      expect(store.messages[2].message.content).toBe('');

      store.marcarAcao(store.messages[2].id, 'cancelada');
      expect(naTela().at(-1)).toEqual(['p3', 'ação 3', 'aguardando']);
    });
  });
});

// #4085 — desfazer, tocar em "Ver e ligar", ligar e voltar ao Guia: o cartão acompanha.
describe('autonomiaGuide store — o cartão do Desfazer', () => {
  const store = useAutonomiaGuideStore();

  afterEach(() => store.reset());

  it('guarda o desfazer e marca a automação que a pessoa ligou depois', () => {
    store.addAssistantMessage({
      content: 'Pronto.',
      execucao: { id: 7, desfazivel: true, passos: [], relatorio: null },
    });
    const conflitos = [
      { motivo: 'ficou_pausada', id: 42 },
      { motivo: 'ficou_pausada', id: 43 },
    ];

    store.atualizarExecucao({
      id: 7,
      desfazivel: false,
      passos: [],
      relatorio: { desfeitas: 1, conflitos },
    });
    store.marcarAutomacao(42, true);
    store.marcarAutomacao(43, true);
    store.marcarAutomacao(43, false);

    const { execucao } = store.messages[0];
    expect(execucao.desfazivel).toBe(false);
    expect(execucao.relatorio.conflitos.map(c => Boolean(c.ligada))).toEqual([
      true,
      false,
    ]);
  });
});
