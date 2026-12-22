import comentariosIa from '../comentariosIa';

// #2212: the comment care of a post (B1, with ?perfil=) or an ad (B2, no
// perfil). Contract: docs/audit/2026-10-30-2212-contrato-api.md.
describe('#ComentariosIaAPI', () => {
  const originalAxios = window.axios;
  const axiosMock = {
    get: vi.fn(() => Promise.resolve()),
    put: vi.fn(() => Promise.resolve()),
    post: vi.fn(() => Promise.resolve()),
  };
  const post = { kind: 'post', id: '1790/1', perfil: 'instagram-7' };
  const ad = { kind: 'ad', id: '120', perfil: 'ignored' };
  const postBase = '/api/v1/accounts/85/seus_posts/posts/1790%2F1';
  const adBase = '/api/v1/accounts/85/crm/meta_ads_connection/ads/120';

  beforeEach(() => {
    window.history.pushState({}, '', '/app/accounts/85/seus-posts/1');
    window.axios = axiosMock;
  });

  afterEach(() => {
    vi.clearAllMocks();
    window.axios = originalAxios;
  });

  it('reads the post care with the profile', () => {
    comentariosIa.getCuidado(post);

    expect(axiosMock.get).toHaveBeenCalledWith(`${postBase}/cuidado`, {
      params: { perfil: 'instagram-7' },
    });
  });

  it('saves the message, para_quem, phrases and status', () => {
    comentariosIa.saveCuidado(post, {
      message: 'Oi! O catálogo: loja.com',
      paraQuem: 'Quem pedir o link',
      phrases: ['Te mandei no privado!'],
      status: 'on',
    });

    expect(axiosMock.put).toHaveBeenCalledWith(
      `${postBase}/cuidado`,
      {
        message: 'Oi! O catálogo: loja.com',
        para_quem: 'Quem pedir o link',
        phrases: ['Te mandei no privado!'],
        status: 'on',
      },
      { params: { perfil: 'instagram-7' } }
    );
  });

  // #3306: how the private message gets to the person; only what came goes.
  it('saves how the private message is delivered', () => {
    const entrega = {
      delivery: 'invite',
      invite_text: 'Siga a gente',
      button: { title: 'Ver', url: 'https://loja.com/' },
      file: 'assinado',
    };
    comentariosIa.saveCuidado(post, { message: 'Oi!', entrega });

    expect(axiosMock.put.mock.lastCall[1]).toMatchObject({
      message: 'Oi!',
      ...entrega,
    });
  });

  // #3306: the agent that only answers comments, created from the post.
  it('creates the agent and rehearses it as a form, because of the file', () => {
    const arquivo = new File(['x'], 'tabela.pdf');
    comentariosIa.ensaiarAgente(post, {
      texto: '',
      perguntas: ['Vocês atendem?', 'Demora?'],
      arquivo,
    });
    comentariosIa.criarAgente(ad, {
      nome: 'Bruno',
      texto: 'Oi',
      assuntoProibido: '',
      ligar: true,
    });

    const [ensaio, criacao] = axiosMock.post.mock.calls;
    expect(ensaio[0]).toBe(`${postBase}/cuidado/agente/ensaio`);
    expect(ensaio[2]).toEqual({ params: { perfil: 'instagram-7' } });
    expect([...ensaio[1].entries()]).toEqual([
      ['texto', ''],
      ['perguntas[]', 'Vocês atendem?'],
      ['perguntas[]', 'Demora?'],
      ['arquivo', arquivo],
    ]);
    expect(criacao[0]).toBe(`${adBase}/cuidado/agente`);
    expect(criacao[2]).toEqual({ params: {} });
    expect([...criacao[1].entries()]).toEqual([
      ['nome', 'Bruno'],
      ['texto', 'Oi'],
      ['assunto_proibido', ''],
      ['ligar', 'true'],
    ]);
  });

  it('asks the preview with para_quem', () => {
    comentariosIa.previa(post, { paraQuem: 'Quem perguntar o preço' });

    expect(axiosMock.post).toHaveBeenCalledWith(
      `${postBase}/cuidado/previa`,
      { para_quem: 'Quem perguntar o preço' },
      { params: { perfil: 'instagram-7' } }
    );
  });

  // #2458: with the AI writing the replies, step 2 sends its fields only when they came.
  it('sends the step 2 fields when the AI writes the replies', () => {
    comentariosIa.saveCuidado(post, {
      message: 'Oi!',
      paraQuem: 'Quem pedir o link',
      phrases: ['Te mandei no privado!'],
      status: 'on',
      escrita: {
        temas: ['link'],
        assuntoProibido: 'reembolso',
        tom: '',
      },
    });
    comentariosIa.previa(post, {
      paraQuem: 'Quem pedir o link',
      escrita: { assuntoProibido: 'reembolso', tom: 'formal' },
    });

    expect(axiosMock.put).toHaveBeenCalledWith(
      `${postBase}/cuidado`,
      {
        message: 'Oi!',
        para_quem: 'Quem pedir o link',
        phrases: ['Te mandei no privado!'],
        status: 'on',
        temas: ['link'],
        assunto_proibido: 'reembolso',
        tom: '',
      },
      { params: { perfil: 'instagram-7' } }
    );
    expect(axiosMock.post).toHaveBeenCalledWith(
      `${postBase}/cuidado/previa`,
      {
        para_quem: 'Quem pedir o link',
        assunto_proibido: 'reembolso',
        tom: 'formal',
      },
      { params: { perfil: 'instagram-7' } }
    );
  });

  it('queues reading the older comments', () => {
    comentariosIa.lerAntigos(post);

    expect(axiosMock.post).toHaveBeenCalledWith(
      `${postBase}/cuidado/ler_antigos`,
      null,
      { params: { perfil: 'instagram-7' } }
    );
  });

  it('asks the agent DM of one comment, in the post and in the ad (#3489)', () => {
    comentariosIa.mandarPrivado(post, 'c-1');
    comentariosIa.mandarPrivado(ad, '17_9');

    expect(axiosMock.post).toHaveBeenCalledWith(
      `${postBase}/cuidado/comentarios/c-1/privado`,
      null,
      { params: { perfil: 'instagram-7' } }
    );
    expect(axiosMock.post).toHaveBeenCalledWith(
      `${adBase}/cuidado/comentarios/17_9/privado`,
      null,
      { params: {} }
    );
  });

  it('asks the photo reading of the step 1 and saves the owner correction (#2454)', () => {
    comentariosIa.foto(post);
    comentariosIa.corrigirFoto(post, 'Bolo de cenoura');
    comentariosIa.foto(ad);

    expect(axiosMock.post).toHaveBeenCalledWith(
      `${postBase}/cuidado/foto`,
      null,
      { params: { perfil: 'instagram-7' } }
    );
    expect(axiosMock.put).toHaveBeenCalledWith(
      `${postBase}/cuidado/foto`,
      { correction: 'Bolo de cenoura' },
      { params: { perfil: 'instagram-7' } }
    );
    expect(axiosMock.post).toHaveBeenCalledWith(
      `${adBase}/cuidado/foto`,
      null,
      {
        params: {},
      }
    );
  });

  it('reads the summary of the comments', () => {
    comentariosIa.getResumo(post);

    expect(axiosMock.get).toHaveBeenCalledWith(`${postBase}/resumo`, {
      params: { perfil: 'instagram-7' },
    });
  });

  it('sends to everyone who asked, and asks whether the post promises something (#4039)', () => {
    comentariosIa.mandarATodos(post);
    comentariosIa.promessa(ad);

    expect(axiosMock.post).toHaveBeenCalledWith(
      `${postBase}/cuidado/mandar_a_quem_pediu`,
      null,
      { params: { perfil: 'instagram-7' } }
    );
    expect(axiosMock.post).toHaveBeenCalledWith(
      `${adBase}/cuidado/promessa`,
      null,
      { params: {} }
    );
  });

  it('uses the ad target without a profile', () => {
    comentariosIa.getCuidado(ad);
    comentariosIa.getResumo(ad);
    comentariosIa.lerAntigos(ad);

    expect(axiosMock.get).toHaveBeenCalledWith(`${adBase}/cuidado`, {
      params: {},
    });
    expect(axiosMock.get).toHaveBeenCalledWith(`${adBase}/resumo`, {
      params: {},
    });
    expect(axiosMock.post).toHaveBeenCalledWith(
      `${adBase}/cuidado/ler_antigos`,
      null,
      { params: {} }
    );
  });

  it('reads the care state of every ad', () => {
    comentariosIa.getCuidadosDosAnuncios();

    expect(axiosMock.get).toHaveBeenCalledWith(
      '/api/v1/accounts/85/crm/meta_ads_connection/cuidados'
    );
  });

  it('lists the cares of a profile and changes all of them', () => {
    comentariosIa.getCuidados('instagram-7');
    comentariosIa.mudarTodos('instagram-7', 'paused');

    expect(axiosMock.get).toHaveBeenCalledWith(
      '/api/v1/accounts/85/seus_posts/cuidados',
      { params: { perfil: 'instagram-7' } }
    );
    expect(axiosMock.put).toHaveBeenCalledWith(
      '/api/v1/accounts/85/seus_posts/cuidados',
      { status: 'paused' },
      { params: { perfil: 'instagram-7' } }
    );
  });

  it('refuses an unknown target', () => {
    expect(() => comentariosIa.getCuidado({ kind: 'story', id: '1' })).toThrow(
      'unknown target'
    );
  });
});
