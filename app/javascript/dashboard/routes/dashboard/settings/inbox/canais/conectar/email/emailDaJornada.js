// #3793 PR 5 — a lógica da jornada de conectar o e-mail, sem tela: o que mostrar com a resposta da descoberta do
// provedor (`GET email_descoberta`), qual tela explica cada código que volta do login do Google ou da Microsoft, os
// servidores a tentar com a senha, a instrução pronta para a IA do navegador e o login que ficou guardado na aba.

// A descoberta → a parte do cartão que aparece embaixo do e-mail.
// 'google' | 'microsoft' | 'outlook_pessoal' | 'senha' | 'senha_de_app' | 'repassa' | 'sem_email' | 'desconhecido'
// | 'indisponivel' | 'invalido'
export const resultadoDaDescoberta = descoberta => {
  const situacao = descoberta?.situacao;
  if (situacao === 'email_invalido') return 'invalido';
  if (situacao === 'so_repassa') return 'repassa';
  if (situacao === 'sem_email') return 'sem_email';
  if (situacao === 'nao_achou') return 'desconhecido';
  if (situacao !== 'achou') return 'indisponivel';
  const { entrada, conta } = descoberta;
  if (entrada === 'google') return 'google';
  if (entrada === 'microsoft')
    return conta === 'pessoal' ? 'outlook_pessoal' : 'microsoft';
  if (entrada === 'senha_de_app') return 'senha_de_app';
  return 'senha';
};

// O Gmail de uma pessoa (@gmail.com), e não o Google Workspace de uma empresa: a chave muda (público Externo, publicado).
export const ehGmailPessoal = descoberta =>
  descoberta?.entrada === 'google' && descoberta?.conta === 'pessoal';

export const dominioDo = email => {
  const texto = String(email || '').trim();
  const arroba = texto.lastIndexOf('@');
  return arroba > 0 ? texto.slice(arroba + 1).toLowerCase() : '';
};

// Erros de digitação comuns nos domínios mais usados. É uma lista fechada: só sugere o que está nela.
const DOMINIOS_TROCADOS = {
  'gmial.com': 'gmail.com',
  'gmal.com': 'gmail.com',
  'gamil.com': 'gmail.com',
  'gmail.con': 'gmail.com',
  'gmail.com.br': 'gmail.com',
  'gmaill.com': 'gmail.com',
  'hotmial.com': 'hotmail.com',
  'hotmal.com': 'hotmail.com',
  'hotmail.con': 'hotmail.com',
  'hotmai.com': 'hotmail.com',
  'outlok.com': 'outlook.com',
  'outloo.com': 'outlook.com',
  'outlook.con': 'outlook.com',
  'yahoo.con': 'yahoo.com',
  'yaho.com': 'yahoo.com',
  'yahoo.com.b': 'yahoo.com.br',
  'icloud.con': 'icloud.com',
};

// "ana@gmial.com" → "ana@gmail.com"; sem sugestão, ''.
export const sugestaoDeDigitacao = email => {
  const dominio = dominioDo(email);
  const certo = DOMINIOS_TROCADOS[dominio];
  if (!certo) return '';
  const texto = String(email).trim();
  return `${texto.slice(0, texto.lastIndexOf('@') + 1)}${certo}`;
};

// O domínio sem e-mail que terminou em .com: quase sempre faltou o .br. A tela só sugere se o .com.br tiver e-mail.
export const sugestaoComBr = email => {
  const dominio = dominioDo(email);
  if (!dominio.endsWith('.com') || dominio.endsWith('.com.br')) return '';
  return `${String(email).trim()}.br`;
};

const PORTAS_COM_TLS_DIRETO = [465, 993];

// Os servidores que a senha vai tentar, na ordem. Da descoberta, quando ela achou; sem ela, os nomes mais comuns no
// servidor do próprio site (o teste ao conectar diz qual responde).
export const servidoresParaTentar = (descoberta, email) => {
  if (descoberta?.servidores?.length) return descoberta.servidores;
  const dominio = dominioDo(email);
  if (!dominio) return [];
  const comum = host => ({
    entrada: { endereco: host, porta: 993, seguranca: 'ssl', login: 'email' },
    saida: { endereco: host, porta: 465, seguranca: 'ssl', login: 'email' },
  });
  return [
    comum(`mail.${dominio}`),
    {
      entrada: {
        endereco: `imap.${dominio}`,
        porta: 993,
        seguranca: 'ssl',
        login: 'email',
      },
      saida: {
        endereco: `smtp.${dominio}`,
        porta: 465,
        seguranca: 'ssl',
        login: 'email',
      },
    },
  ];
};

const loginDo = (email, tipo) =>
  tipo === 'parte_local' ? String(email).split('@')[0] : email;

// O pedido de criar a caixa com a entrada (IMAP) e a saída (SMTP) prontas. O servidor confere os dois antes de criar.
// A entrada é sempre com TLS direto: o canal não faz STARTTLS no IMAP, e a senha nunca vai sem criptografia. O
// servidor que a descoberta deu com STARTTLS (porta 143) é tentado na 993, a porta com TLS dele.
export const caixaComSenha = ({ email, senha, servidor }) => {
  const { entrada, saida } = servidor;
  const entradaComStarttls =
    entrada.seguranca === 'starttls' &&
    !PORTAS_COM_TLS_DIRETO.includes(Number(entrada.porta));
  const saidaTlsDireto =
    saida.seguranca === 'ssl' || PORTAS_COM_TLS_DIRETO.includes(saida.porta);
  return {
    name: email,
    channel: {
      type: 'email',
      email,
      imap_enabled: true,
      imap_address: entrada.endereco,
      imap_port: entradaComStarttls ? 993 : Number(entrada.porta),
      imap_enable_ssl: true,
      imap_login: loginDo(email, entrada.login),
      imap_password: senha,
      imap_authentication: 'login',
      smtp_enabled: true,
      smtp_address: saida.endereco,
      smtp_port: Number(saida.porta),
      smtp_login: loginDo(email, saida.login),
      smtp_password: senha,
      smtp_domain: dominioDo(email),
      smtp_enable_ssl_tls: saidaTlsDireto,
      smtp_enable_starttls_auto: !saidaTlsDireto,
      smtp_authentication: 'login',
    },
  };
};

// Os motivos do servidor ao conferir a senha (EmailConexao::FalhaNoTeste) que valem tentar o próximo servidor: a
// entrada ou a saída que não respondeu (o próximo par pode ter o endereço certo).
const DE_SERVIDOR = ['entrada_servidor', 'entrada_falhou', 'saida_servidor'];
export const tentaOProximo = codigo => DE_SERVIDOR.includes(codigo);

// De todas as tentativas, o motivo que explica: a senha recusada pesa mais que o servidor que não respondeu.
const PESO = [
  'email_ja_conectado',
  'servidor_recusado',
  'entrada_senha',
  'saida_senha',
  'saida_recusou',
  'saida_falhou',
  'saida_servidor',
  'entrada_servidor',
  'entrada_falhou',
];
export const motivoQueExplica = codigos => {
  const achado = PESO.find(codigo => codigos.includes(codigo));
  return achado || 'entrada_falhou';
};

// O código que voltou do login (?oauth_error) → a tela que explica e leva ao conserto.
const DO_LOGIN = {
  access_denied: 'cancelado',
  AADSTS65004: 'cancelado',
  gmail_sem_permissao: 'faltou_permissao',
  conta_diferente: 'outra_conta',
  email_ja_conectado: 'em_outra_conta',
  sem_permissao_para_trocar: 'so_admin',
  login_expirou: 'expirou',
  invalid_grant: 'expirou',
  caixa_nao_existe: 'falhou',
  AADSTS7000215: 'me1',
  AADSTS7000222: 'segredo_vencido',
  AADSTS700016: 'me2',
  AADSTS90002: 'me2',
  AADSTS50194: 'me2',
  AADSTS50020: 'me5',
  AADSTS65001: 'aprovar',
  AADSTS90094: 'aprovar',
  consent_required: 'aprovar',
};
export const telaDoErro = (codigo, provedor) => {
  if (['invalid_client', 'unauthorized_client'].includes(codigo))
    return provedor === 'microsoft' ? 'me1' : 'ge1';
  if (['redirect_uri_mismatch', 'AADSTS50011'].includes(codigo))
    return provedor === 'microsoft' ? 'me3' : 'ge2';
  return DO_LOGIN[codigo] || 'falhou';
};

// Os erros que o Google e a Microsoft mostram na página deles, sem voltar ao painel: a pessoa volta à aba e diz qual
// viu. Só os possíveis em cada caminho. O 403 access_denied do Google é a chave em teste: o e-mail não está na lista.
export const errosDaPaginaDoProvedor = (provedor, gmailPessoal) => {
  if (provedor === 'microsoft')
    return [
      { codigo: 'AADSTS65001', tela: 'aprovar' },
      { codigo: 'AADSTS50011', tela: 'me3' },
      { codigo: 'AADSTS50020', tela: 'me5' },
      { codigo: 'AADSTS700016', tela: 'me2' },
    ];
  if (gmailPessoal)
    return [
      { codigo: 'access_denied', tela: 'ge8' },
      { codigo: 'client_user_mismatch', tela: 'ge7' },
      { codigo: 'redirect_uri_mismatch', tela: 'ge2' },
    ];
  return [
    { codigo: 'access_denied', tela: 'ge8' },
    { codigo: 'org_internal', tela: 'ge5' },
    { codigo: 'admin_policy_enforced', tela: 'ge6' },
    { codigo: 'redirect_uri_mismatch', tela: 'ge2' },
  ];
};

// A chave da conta que nenhum e-mail usou ainda. Quem não lê as integrações (403) sabe disso pela descoberta, sem o ID.
export const chaveSemUso = (chave, descoberta) => {
  if (chave?.estado === 'sem_permissao') return !!descoberta?.chave_nunca_usada;
  return (
    chave?.estado === 'pronta' &&
    !!chave.configurada &&
    !!chave.daConta &&
    !chave.caixas
  );
};

// A chave da conta só conta como pronta depois que um e-mail entrou com ela: salva e nunca usada (de um teste antigo,
// de outro projeto, em teste no Google), a tela pede uma conferida antes do login. A que a pessoa acabou de salvar pelo
// guia não pede: quem a criou acabou de fazer cada passo. Se a volta do login falhar, ela ainda conta como sem uso.
export const chaveAConferir = chave =>
  chave?.estado === 'pronta' && chaveSemUso(chave) && !chave.nova;

// O dia em que a chave foi salva (AAAA-MM-DD do servidor), por extenso no idioma da tela. Sem data, vazio.
export const dataDaChave = (iso, idioma) => {
  const [ano, mes, dia] = String(iso || '')
    .split('-')
    .map(Number);
  if (!ano || !mes || !dia) return '';
  return new Intl.DateTimeFormat(String(idioma || 'pt-BR').replace('_', '-'), {
    day: 'numeric',
    month: 'long',
    year: 'numeric',
  }).format(new Date(ano, mes - 1, dia));
};

// Os nomes das caixas numa frase ("Vendas, Suporte e mais 2"): o servidor manda até 5, e o resto vira "mais N".
export const nomesNaFrase = (nomes, total, idioma, mais) => {
  const lista = [...(nomes || [])];
  if (total > lista.length && lista.length)
    lista.push(mais(total - lista.length));
  return new Intl.ListFormat(String(idioma || 'pt-BR').replace('_', '-'), {
    type: 'conjunction',
  }).format(lista);
};

// O nome do app e do projeto no Google e na Microsoft: a marca da instalação, sem ponto (o projeto do Google não aceita).
export const nomeDoApp = marca =>
  String(marca || '')
    .split('.')
    .join('');

// Os passos dos guias, na ordem. O de @gmail.com troca o passo 1 e o 3 (público Externo, publicado).
export const PASSOS_DO_GOOGLE = ['g1', 'g2', 'g3', 'g4', 'g5'];
export const PASSOS_DO_GMAIL = ['g1x', 'g2', 'g3x', 'g4', 'g5'];
export const PASSOS_DA_MICROSOFT = ['m1', 'm2', 'm3'];

// ID do Google: termina com .apps.googleusercontent.com.
export const pareceIdDoGoogle = id =>
  String(id || '')
    .trim()
    .endsWith('.apps.googleusercontent.com');

const HEXA = '0123456789abcdef';
// Os IDs da Microsoft são GUIDs: 8-4-4-4-12 letras de 0 a f.
export const pareceGuid = valor => {
  const partes = String(valor || '')
    .trim()
    .toLowerCase()
    .split('-');
  const tamanhos = [8, 4, 4, 4, 12];
  return (
    partes.length === 5 &&
    partes.every(
      (parte, indice) =>
        parte.length === tamanhos[indice] &&
        [...parte].every(letra => HEXA.includes(letra))
    )
  );
};

// O login começado nesta aba: a volta (com erro, ou sem nada) sabe qual e-mail e qual provedor eram.
const CHAVE_DO_LOGIN = 'conectarEmail:login';
const VALE_POR = 30 * 60 * 1000;
export const lembrarLogin = (dados, agora = Date.now()) => {
  try {
    window.sessionStorage.setItem(
      CHAVE_DO_LOGIN,
      JSON.stringify({ ...dados, em: agora })
    );
  } catch {
    // Aba sem armazenamento (modo privado antigo): a volta cai na tela de sempre, que também explica.
  }
};
export const loginGuardado = (agora = Date.now()) => {
  try {
    const dados = JSON.parse(
      window.sessionStorage.getItem(CHAVE_DO_LOGIN) || 'null'
    );
    return dados && agora - dados.em < VALE_POR ? dados : null;
  } catch {
    return null;
  }
};
export const esquecerLogin = () => {
  try {
    window.sessionStorage.removeItem(CHAVE_DO_LOGIN);
  } catch {
    // nada a esquecer
  }
};

// O e-mail e a descoberta dele ficam na aba enquanto a pessoa anda pelo guia (F5, voltar do navegador). A descoberta
// traz o estado da chave da conta (chave_nunca_usada): o guardado de outra conta da mesma aba não vale.
const CHAVE_DO_EMAIL = 'conectarEmail:email';
export const guardarEmail = dados => {
  try {
    window.sessionStorage.setItem(CHAVE_DO_EMAIL, JSON.stringify(dados));
  } catch {
    // sem armazenamento: o guia pede o e-mail de novo
  }
};
export const emailGuardado = conta => {
  try {
    const dados = JSON.parse(
      window.sessionStorage.getItem(CHAVE_DO_EMAIL) || 'null'
    );
    if (dados?.conta && conta && String(dados.conta) !== String(conta))
      return null;
    return dados;
  } catch {
    return null;
  }
};

// Os endereços dos consoles, para o botão de cada passo abrir a tela certa. No Gmail pessoal, o Google abre já na
// conta do e-mail que vai ser conectado (authuser): a chave só serve a quem a criou.
const GOOGLE_CLOUD = 'https://console.cloud.google.com';
export const LINKS_DO_GOOGLE = {
  projeto: '/projectcreate',
  gmail: '/apis/library/gmail.googleapis.com',
  agenda: '/apis/library/calendar-json.googleapis.com',
  app: '/auth/overview',
  publico: '/auth/audience',
  criarChave: '/auth/clients/create',
  chaves: '/auth/clients',
};
export const linkDoGoogle = (qual, email, pessoal) => {
  const endereco = `${GOOGLE_CLOUD}${LINKS_DO_GOOGLE[qual]}`;
  return pessoal && email
    ? `${endereco}?authuser=${encodeURIComponent(email)}`
    : endereco;
};
// #3793 PR 7 (r1): a chave do app no Google Cloud, onde se cria a chave secreta nova. Sem o ID, a lista de chaves.
export const linkDaChaveDoGoogle = clientId => {
  const lista = linkDoGoogle('chaves');
  return clientId ? `${lista}/${encodeURIComponent(clientId)}` : lista;
};
export const ADMIN_DO_GOOGLE = 'https://admin.google.com/ac/owl/list';

const ENTRA = 'https://entra.microsoft.com/#view/Microsoft_AAD_RegisteredApps';
// Sem o ID do app, a lista de apps: a pessoa clica no dela.
export const linkDaMicrosoft = (qual, appId) => {
  if (qual === 'registrar') return `${ENTRA}/CreateApplicationBlade`;
  if (!appId) return `${ENTRA}/ApplicationsListBlade`;
  const parte = qual === 'segredos' ? 'Credentials' : 'Authentication';
  return `${ENTRA}/ApplicationMenuBlade/~/${parte}/appId/${appId}`;
};

export const PAGINA_DO_CLAUDE = 'https://claude.ai/chrome';
export const PAGINA_DO_CHATGPT = 'https://chatgpt.com';
// A página oficial da KingHost que mostra onde ligar o SMTP internacional.
export const AJUDA_DA_KINGHOST =
  'https://king.host/wiki/artigo/como-ativar-o-smtp-internacional/';

// O pedido pronto, para a pessoa mandar pelo WhatsApp dela a quem administra.
export const linkDoWhatsapp = texto =>
  `https://wa.me/?text=${encodeURIComponent(texto)}`;

// A validade do segredo da Microsoft: o prazo mais longo que ela oferece vem escolhido.
export const MESES_DO_SEGREDO = [24, 18, 12, 6];

// Onde criar a senha de app nos provedores que pedem uma (a conferir na conta de teste).
export const PAGINA_DA_SENHA_DE_APP = {
  yahoo: 'https://login.yahoo.com/account/security',
  icloud: 'https://account.apple.com/account/manage',
};

// Onde ligar o acesso por apps, quando o provedor desliga por padrão: a chave do texto em ERRO_SENHA.ONDE_LIGAR.
export const ondeLigarOAcesso = provedor => {
  if (!provedor) return '';
  if (provedor.startsWith('uol_host')) return 'uol_host';
  return ['titan', 'zoho'].includes(provedor) ? provedor : '';
};

// "Como você abre o seu e-mail?": a escolha da pessoa vira o que a descoberta teria dito.
const DOMINIOS_PESSOAIS_DA_MICROSOFT = [
  'outlook.com',
  'hotmail.com',
  'live.com',
  'msn.com',
  'outlook.com.br',
  'hotmail.com.br',
];
export const descobertaPelaEscolha = (escolha, email) => {
  const dominio = dominioDo(email);
  if (escolha === 'gmail')
    return {
      situacao: 'achou',
      provedor: 'google',
      nome: 'Google',
      entrada: 'google',
      conta: dominio === 'gmail.com' ? 'pessoal' : 'empresa',
      servidores: [],
      avisos: [],
    };
  if (escolha === 'outlook')
    return {
      situacao: 'achou',
      provedor: 'microsoft',
      nome: 'Microsoft',
      entrada: 'microsoft',
      conta: DOMINIOS_PESSOAIS_DA_MICROSOFT.includes(dominio)
        ? 'pessoal'
        : 'empresa',
      servidores: [],
      avisos: [],
    };
  return { situacao: 'nao_achou', avisos: [], escolhido: escolha };
};

// O e-mail que já é um canal desta conta.
export const caixaDoEmail = (caixas, email) => {
  const procurado = String(email || '')
    .trim()
    .toLowerCase();
  return (caixas || []).find(
    caixa =>
      caixa.channel_type === 'Channel::Email' &&
      String(caixa.email || '').toLowerCase() === procurado
  );
};

// O mínimo para perguntar: algo antes do @ e um domínio com ponto. A conferência de verdade é a do servidor.
export const pareceEmail = email => {
  const texto = String(email || '').trim();
  const arroba = texto.lastIndexOf('@');
  const dominio = dominioDo(texto);
  return (
    arroba > 0 &&
    !texto.includes(' ') &&
    dominio.includes('.') &&
    !dominio.startsWith('.') &&
    !dominio.endsWith('.')
  );
};
