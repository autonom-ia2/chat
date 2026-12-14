import {
  caixaComSenha,
  chaveAConferir,
  chaveSemUso,
  dataDaChave,
  nomesNaFrase,
  caixaDoEmail,
  descobertaPelaEscolha,
  errosDaPaginaDoProvedor,
  linkDaMicrosoft,
  linkDoGoogle,
  lembrarLogin,
  loginGuardado,
  esquecerLogin,
  motivoQueExplica,
  nomeDoApp,
  ondeLigarOAcesso,
  pareceEmail,
  pareceGuid,
  pareceIdDoGoogle,
  resultadoDaDescoberta,
  servidoresParaTentar,
  sugestaoComBr,
  sugestaoDeDigitacao,
  telaDoErro,
  tentaOProximo,
  emailGuardado,
  guardarEmail,
} from '../emailDaJornada';

// #3793 PR 5 — a lógica da jornada do e-mail, sem tela.

describe('resultadoDaDescoberta', () => {
  it.each([
    [{ situacao: 'achou', entrada: 'google', conta: 'empresa' }, 'google'],
    [
      { situacao: 'achou', entrada: 'microsoft', conta: 'empresa' },
      'microsoft',
    ],
    [
      { situacao: 'achou', entrada: 'microsoft', conta: 'pessoal' },
      'outlook_pessoal',
    ],
    [{ situacao: 'achou', entrada: 'senha' }, 'senha'],
    [{ situacao: 'achou', entrada: 'senha_de_app' }, 'senha_de_app'],
    [{ situacao: 'so_repassa' }, 'repassa'],
    [{ situacao: 'sem_email' }, 'sem_email'],
    [{ situacao: 'nao_achou' }, 'desconhecido'],
    [{ situacao: 'indisponivel' }, 'indisponivel'],
    [{ situacao: 'email_invalido' }, 'invalido'],
    [null, 'indisponivel'],
  ])('%o → %s', (descoberta, esperado) => {
    expect(resultadoDaDescoberta(descoberta)).toBe(esperado);
  });
});

describe('o e-mail digitado', () => {
  it('sugere o domínio certo só da lista fechada', () => {
    expect(sugestaoDeDigitacao('ana@gmial.com')).toBe('ana@gmail.com');
    expect(sugestaoDeDigitacao('ana@hotmial.com')).toBe('ana@hotmail.com');
    expect(sugestaoDeDigitacao('ana@lojadaana.com')).toBe('');
  });

  it('sugere o .com.br quando terminou em .com', () => {
    expect(sugestaoComBr('ana@loja.com')).toBe('ana@loja.com.br');
    expect(sugestaoComBr('ana@loja.com.br')).toBe('');
    expect(sugestaoComBr('ana@loja.net')).toBe('');
  });

  it('confere o formato mínimo', () => {
    expect(pareceEmail('ana@loja.com.br')).toBe(true);
    expect(pareceEmail('ana@loja')).toBe(false);
    expect(pareceEmail('@loja.com')).toBe(false);
    expect(pareceEmail('ana loja@loja.com')).toBe(false);
    expect(pareceEmail('ana@loja.')).toBe(false);
  });

  it('acha o canal de e-mail que já existe, sem diferença de maiúscula', () => {
    const caixas = [
      { id: 1, channel_type: 'Channel::Api', email: 'ana@loja.com' },
      { id: 2, channel_type: 'Channel::Email', email: 'Ana@Loja.com' },
    ];
    expect(caixaDoEmail(caixas, 'ana@loja.com').id).toBe(2);
    expect(caixaDoEmail(caixas, 'bia@loja.com')).toBeUndefined();
  });
});

describe('a senha', () => {
  it('usa os servidores da descoberta, ou os mais comuns do domínio', () => {
    const daDescoberta = [{ entrada: { endereco: 'imap.x' }, saida: {} }];
    expect(servidoresParaTentar({ servidores: daDescoberta }, 'a@b.com')).toBe(
      daDescoberta
    );
    const comuns = servidoresParaTentar(
      { situacao: 'nao_achou' },
      'ana@loja.com.br'
    );
    expect(comuns.map(s => s.entrada.endereco)).toEqual([
      'mail.loja.com.br',
      'imap.loja.com.br',
    ]);
    expect(comuns.map(s => s.saida.endereco)).toEqual([
      'mail.loja.com.br',
      'smtp.loja.com.br',
    ]);
  });

  it('monta o canal com a entrada e a saída, e o login pela parte do e-mail quando o provedor pede (a entrada vai com TLS direto)', () => {
    const pedido = caixaComSenha({
      email: 'ana@loja.com.br',
      senha: 'segredo',
      servidor: {
        entrada: {
          endereco: 'imap.loja.com.br',
          porta: 143,
          seguranca: 'starttls',
          login: 'parte_local',
        },
        saida: {
          endereco: 'smtp.loja.com.br',
          porta: 587,
          seguranca: 'starttls',
          login: 'email',
        },
      },
    });
    expect(pedido.channel).toMatchObject({
      type: 'email',
      email: 'ana@loja.com.br',
      imap_enabled: true,
      imap_address: 'imap.loja.com.br',
      imap_port: 993,
      imap_enable_ssl: true,
      imap_login: 'ana',
      smtp_address: 'smtp.loja.com.br',
      smtp_port: 587,
      smtp_login: 'ana@loja.com.br',
      smtp_enable_ssl_tls: false,
      smtp_enable_starttls_auto: true,
      smtp_domain: 'loja.com.br',
    });
  });

  it('tenta o próximo só quando o servidor não respondeu, e explica pelo motivo mais forte', () => {
    expect(tentaOProximo('entrada_servidor')).toBe(true);
    expect(tentaOProximo('entrada_senha')).toBe(false);
    expect(tentaOProximo('saida_servidor')).toBe(true);
    expect(tentaOProximo('servidor_recusado')).toBe(false);
    expect(motivoQueExplica(['servidor_recusado', 'entrada_senha'])).toBe(
      'servidor_recusado'
    );
    expect(motivoQueExplica(['saida_servidor', 'entrada_senha'])).toBe(
      'entrada_senha'
    );
    expect(motivoQueExplica(['entrada_servidor', 'entrada_senha'])).toBe(
      'entrada_senha'
    );
    expect(motivoQueExplica(['entrada_servidor', 'entrada_servidor'])).toBe(
      'entrada_servidor'
    );
    expect(motivoQueExplica([])).toBe('entrada_falhou');
  });

  it('sabe onde ligar o acesso por apps', () => {
    expect(ondeLigarOAcesso('uol_host_premium')).toBe('uol_host');
    expect(ondeLigarOAcesso('zoho')).toBe('zoho');
    expect(ondeLigarOAcesso('locaweb')).toBe('');
  });
});

describe('a volta do login', () => {
  it.each([
    ['access_denied', 'google', 'cancelado'],
    ['gmail_sem_permissao', 'google', 'faltou_permissao'],
    ['conta_diferente', 'google', 'outra_conta'],
    ['email_ja_conectado', 'microsoft', 'em_outra_conta'],
    ['sem_permissao_para_trocar', 'google', 'so_admin'],
    ['login_expirou', 'google', 'expirou'],
    ['invalid_client', 'google', 'ge1'],
    ['invalid_client', 'microsoft', 'me1'],
    ['redirect_uri_mismatch', 'google', 'ge2'],
    ['AADSTS50011', 'microsoft', 'me3'],
    ['AADSTS7000222', 'microsoft', 'segredo_vencido'],
    ['AADSTS700016', 'microsoft', 'me2'],
    ['AADSTS65001', 'microsoft', 'aprovar'],
    ['token_exchange_failed', 'google', 'falhou'],
  ])('%s (%s) → %s', (codigo, provedor, tela) => {
    expect(telaDoErro(codigo, provedor)).toBe(tela);
  });

  it('lista só os erros possíveis na página de cada provedor', () => {
    expect(
      errosDaPaginaDoProvedor('google', true).map(e => e.codigo)
    ).toContain('client_user_mismatch');
    expect(
      errosDaPaginaDoProvedor('google', false).map(e => e.codigo)
    ).toContain('admin_policy_enforced');
    expect(errosDaPaginaDoProvedor('microsoft').map(e => e.tela)).toContain(
      'aprovar'
    );
  });

  // #3793: o 403 do Google (chave em teste) aparece nos dois caminhos e leva ao conserto da chave.
  it('o 403 da chave em teste está na lista do Google, nunca na da Microsoft', () => {
    [true, false].forEach(pessoal =>
      expect(errosDaPaginaDoProvedor('google', pessoal)[0]).toEqual({
        codigo: 'access_denied',
        tela: 'ge8',
      })
    );
    expect(
      errosDaPaginaDoProvedor('microsoft').map(e => e.codigo)
    ).not.toContain('access_denied');
  });

  it('só a chave da conta salva e nunca usada pede a conferida', () => {
    const salva = {
      estado: 'pronta',
      configurada: true,
      daConta: true,
      caixas: 0,
    };
    expect(chaveAConferir(salva)).toBe(true);
    expect(chaveAConferir({ ...salva, caixas: 2 })).toBe(false);
    expect(chaveAConferir({ ...salva, nova: true })).toBe(false);
    expect(chaveAConferir({ ...salva, daConta: false })).toBe(false);
    expect(chaveAConferir({ ...salva, configurada: false })).toBe(false);
    expect(chaveAConferir({ ...salva, estado: 'sem_permissao' })).toBe(false);
  });

  it('a chave sem uso: a recém-salva continua sem uso, e quem não lê a chave sabe pela descoberta', () => {
    const salva = {
      estado: 'pronta',
      configurada: true,
      daConta: true,
      caixas: 0,
    };
    expect(chaveSemUso({ ...salva, nova: true })).toBe(true);
    expect(chaveSemUso({ ...salva, caixas: 1 })).toBe(false);
    const semPermissao = { estado: 'sem_permissao' };
    expect(chaveSemUso(semPermissao, { chave_nunca_usada: true })).toBe(true);
    expect(chaveSemUso(semPermissao, { chave_nunca_usada: false })).toBe(false);
    expect(chaveSemUso(semPermissao, null)).toBe(false);
  });

  it('a data da chave por extenso e os nomes das caixas numa frase', () => {
    expect(dataDaChave('2026-11-02', 'pt_BR')).toBe('2 de novembro de 2026');
    expect(dataDaChave('', 'pt_BR')).toBe('');
    const mais = n => `mais ${n}`;
    expect(nomesNaFrase(['Vendas'], 1, 'pt_BR', mais)).toBe('Vendas');
    expect(nomesNaFrase(['Vendas', 'Suporte'], 2, 'pt_BR', mais)).toBe(
      'Vendas e Suporte'
    );
    expect(nomesNaFrase(['A', 'B', 'C', 'D', 'E'], 7, 'pt_BR', mais)).toBe(
      'A, B, C, D, E e mais 2'
    );
  });

  it('o e-mail guardado de outra conta da mesma aba não vale', () => {
    guardarEmail({ email: 'a@b.com', descoberta: {}, conta: '16' });
    expect(emailGuardado('16')).toMatchObject({ email: 'a@b.com' });
    expect(emailGuardado('18')).toBe(null);
  });

  it('guarda o login na aba por 30 minutos', () => {
    lembrarLogin({ provedor: 'google', email: 'a@b.com' }, 1000);
    expect(loginGuardado(1000 + 29 * 60 * 1000)).toMatchObject({
      provedor: 'google',
    });
    expect(loginGuardado(1000 + 31 * 60 * 1000)).toBeNull();
    esquecerLogin();
    expect(loginGuardado(1000)).toBeNull();
  });
});

describe('a chave', () => {
  it('confere o formato dos códigos sem regex', () => {
    expect(pareceIdDoGoogle('123-abc.apps.googleusercontent.com')).toBe(true);
    expect(pareceIdDoGoogle('GOCSPX-abc')).toBe(false);
    expect(pareceGuid('6731de76-14a6-49ae-97bc-6eba6914391e')).toBe(true);
    expect(pareceGuid('6731de76-14a6-49ae-97bc-6eba6914391')).toBe(false);
    expect(pareceGuid('Abc8Q~segredo')).toBe(false);
  });

  it('dá ao app o nome da marca, sem ponto', () => {
    expect(nomeDoApp('Autonom.ia')).toBe('Autonomia');
    expect(nomeDoApp('Chat2You')).toBe('Chat2You');
  });

  it('abre o Google Cloud na conta do Gmail pessoal', () => {
    expect(linkDoGoogle('projeto', 'ana@gmail.com', true)).toBe(
      'https://console.cloud.google.com/projectcreate?authuser=ana%40gmail.com'
    );
    expect(linkDoGoogle('projeto', 'ana@loja.com', false)).toBe(
      'https://console.cloud.google.com/projectcreate'
    );
  });

  it('abre o app na Microsoft pelo ID, ou a lista sem ele', () => {
    expect(linkDaMicrosoft('segredos', 'x-1')).toContain(
      '/Credentials/appId/x-1'
    );
    expect(linkDaMicrosoft('segredos', '')).toContain('ApplicationsListBlade');
  });
});

it('a escolha de onde fica vira a descoberta', () => {
  expect(descobertaPelaEscolha('gmail', 'ana@gmail.com')).toMatchObject({
    entrada: 'google',
    conta: 'pessoal',
  });
  expect(descobertaPelaEscolha('gmail', 'ana@loja.com')).toMatchObject({
    entrada: 'google',
    conta: 'empresa',
  });
  expect(descobertaPelaEscolha('outlook', 'ana@hotmail.com')).toMatchObject({
    conta: 'pessoal',
  });
  expect(descobertaPelaEscolha('nao_sei', 'ana@loja.com')).toMatchObject({
    situacao: 'nao_achou',
  });
});
