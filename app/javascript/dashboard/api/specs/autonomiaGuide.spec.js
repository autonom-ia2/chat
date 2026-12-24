import AutonomiaGuideAPI from '../autonomiaGuide';

// #895 — o transcritor decide o formato pela extensão: ela tem que bater com
// o áudio gravado (OGG no Chrome/Firefox, MP3 no Safari).
describe('#AutonomiaGuideAPI.transcrever', () => {
  const originalAxios = window.axios;
  const post = vi.fn(() => Promise.resolve());

  beforeEach(() => {
    window.axios = { post };
  });

  afterEach(() => {
    window.axios = originalAxios;
    post.mockClear();
  });

  const nomeEnviado = () => post.mock.calls[0][1].get('file').name;

  it.each([
    ['audio/ogg', 'voz.ogg'],
    ['audio/ogg;codecs=opus', 'voz.ogg'],
    ['audio/mp3', 'voz.mp3'],
    ['audio/mpeg', 'voz.mp3'],
    ['audio/mp4', 'voz.mp4'],
    ['audio/webm', 'voz.webm'],
    ['', 'voz.webm'],
  ])('áudio %s sobe como %s', (tipo, nome) => {
    AutonomiaGuideAPI.transcrever(new Blob(['a'], { type: tipo }));

    expect(post.mock.calls[0][0]).toContain('/transcricao');
    expect(nomeEnviado()).toBe(nome);
  });
});

// #4083 — a repetição automática nunca vai ao endereço que executa: no deploy,
// um servidor antigo mandaria a mensagem outra vez.
describe('#AutonomiaGuideAPI — a ação do cartão', () => {
  const originalAxios = window.axios;
  const post = vi.fn(() => Promise.resolve());

  beforeEach(() => {
    window.axios = { post };
  });

  afterEach(() => {
    window.axios = originalAxios;
    post.mockClear();
  });

  it.each([
    [false, '/acoes/executar'],
    [true, '/acoes/repetir'],
  ])('repetição %s chama %s com o mesmo pedido', (repeticao, endereco) => {
    AutonomiaGuideAPI.executarAcao({
      acao: 'x',
      dados: { a: 1 },
      pedidoId: 'p1',
      repeticao,
    });

    const [url, corpo] = post.mock.calls[0];
    expect(url.endsWith(endereco)).toBe(true);
    expect(corpo).toEqual({ acao: 'x', dados: { a: 1 }, pedido_id: 'p1' });
  });

  // #4085 — a hora marcada passou, e a pessoa tocou em "Mandar agora".
  it('"Mandar agora" vai marcado, também na repetição', () => {
    [false, true].forEach(repeticao =>
      AutonomiaGuideAPI.executarAcao({ acao: 'x', repeticao, agora: true })
    );

    expect(post.mock.calls.map(([, corpo]) => corpo.agora)).toEqual([
      true,
      true,
    ]);
  });

  it('o "Não" vai para o endereço próprio', () => {
    AutonomiaGuideAPI.recusarAcao('p1');

    const [url, corpo] = post.mock.calls[0];
    expect(url.endsWith('/acoes/recusar')).toBe(true);
    expect(corpo).toEqual({ pedido_id: 'p1' });
  });
});

// #4083 — a mensagem que vai outra vez leva o mesmo id: para o servidor é uma só.
describe('#AutonomiaGuideAPI.chat', () => {
  const originalAxios = window.axios;
  const post = vi.fn(() => Promise.resolve());

  beforeEach(() => {
    window.axios = { post };
  });

  afterEach(() => {
    window.axios = originalAxios;
    post.mockClear();
  });

  it('manda o id que a tela sorteou', () => {
    AutonomiaGuideAPI.chat({ message: 'oi', pedidoId: 'p1' });

    expect(post.mock.calls[0][1]).toMatchObject({
      message: 'oi',
      pedido_id: 'p1',
      acompanha_outro: true,
    });
  });

  it('sem id, o servidor sorteia', () => {
    AutonomiaGuideAPI.chat({ message: 'oi' });

    expect(post.mock.calls[0][1]).not.toHaveProperty('pedido_id');
  });
});
