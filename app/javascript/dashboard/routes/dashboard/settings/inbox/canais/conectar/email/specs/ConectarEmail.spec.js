import { reactive } from 'vue';
import { mount, flushPromises } from '@vue/test-utils';
import ConectarEmail from '../ConectarEmail.vue';
import EmailDescobertaAPI from 'dashboard/api/channel/emailDescoberta';
import EmailOauthAppAPI from 'dashboard/api/channel/emailOauthApp';
import googleClient from 'dashboard/api/channel/googleClient';
import microsoftClient from 'dashboard/api/channel/microsoftClient';
import WebChannel from 'dashboard/api/channel/webChannel';
import { criarLoja, global, traduzir } from './apoioDoEmail';
import { lembrarLogin, guardarEmail } from '../emailDaJornada';

// #3793 PR 5 — a jornada de conectar o e-mail: a pergunta, o que a descoberta respondeu, a senha, o guia da chave, a IA
// e a volta do login com cada erro.

vi.mock('vue-i18n', async () => {
  const { traduzir: t } = await import('./apoioDoEmail');
  return { useI18n: () => ({ t, locale: { value: 'pt_BR' } }) };
});
const { rota, push, replace } = vi.hoisted(() => ({
  rota: { atual: null },
  push: vi.fn(),
  replace: vi.fn(),
}));
vi.mock('vue-router', () => ({
  useRoute: () => rota.atual,
  useRouter: () => ({ push, replace, resolve: () => ({ href: '/app/x' }) }),
}));
vi.mock('dashboard/api/channel/emailDescoberta', () => ({
  default: { descobrir: vi.fn() },
}));
vi.mock('dashboard/api/channel/emailOauthApp', () => ({
  default: { get: vi.fn(), update: vi.fn() },
}));
vi.mock('dashboard/api/channel/googleClient', () => ({
  default: { generateAuthorization: vi.fn() },
}));
vi.mock('dashboard/api/channel/microsoftClient', () => ({
  default: { generateAuthorization: vi.fn() },
}));
vi.mock('dashboard/api/channel/webChannel', () => ({
  default: { create: vi.fn() },
}));
vi.mock('shared/helpers/clipboard', () => ({
  copyTextToClipboard: vi.fn(() => Promise.resolve()),
}));

const atual = reactive({
  name: 'settings_inboxes_page_channel',
  params: { accountId: '7', sub_page: 'email' },
  query: {},
});
rota.atual = atual;
const irPara = destino => {
  atual.query = { ...(destino.query || {}) };
};

const estado = reactive({});
const montar = async () => {
  const wrapper = mount(ConectarEmail, {
    global: global(criarLoja(estado), atual),
  });
  await flushPromises();
  return wrapper;
};
const perguntar = async (wrapper, email) => {
  await wrapper.find('[data-campo="email"] input').setValue(email);
  await wrapper.find('[data-pergunta-do-email] form').trigger('submit');
  await flushPromises();
};

const GOOGLE_EMPRESA = {
  situacao: 'achou',
  provedor: 'google',
  nome: 'Google',
  entrada: 'google',
  conta: 'empresa',
  servidores: [],
  avisos: [],
};
const GMAIL = { ...GOOGLE_EMPRESA, conta: 'pessoal' };
const MICROSOFT = {
  situacao: 'achou',
  provedor: 'microsoft',
  nome: 'Microsoft',
  entrada: 'microsoft',
  conta: 'empresa',
  servidores: [],
  avisos: [],
};
const YAHOO = {
  situacao: 'achou',
  provedor: 'yahoo',
  nome: 'Yahoo',
  entrada: 'senha_de_app',
  avisos: [],
  servidores: [
    {
      entrada: {
        endereco: 'imap.mail.yahoo.com',
        porta: 993,
        seguranca: 'ssl',
        login: 'email',
      },
      saida: {
        endereco: 'smtp.mail.yahoo.com',
        porta: 465,
        seguranca: 'ssl',
        login: 'email',
      },
    },
  ],
};
const LOCAWEB = {
  situacao: 'achou',
  provedor: 'locaweb',
  nome: 'Locaweb',
  entrada: 'senha',
  avisos: [],
  servidores: [
    {
      entrada: {
        endereco: 'email-ssl.com.br',
        porta: 993,
        seguranca: 'ssl',
        login: 'email',
      },
      saida: {
        endereco: 'email-ssl.com.br',
        porta: 465,
        seguranca: 'ssl',
        login: 'email',
      },
    },
    {
      entrada: {
        endereco: 'imap.loja.com.br',
        porta: 993,
        seguranca: 'ssl',
        login: 'email',
      },
      saida: {
        endereco: 'smtp.loja.com.br',
        porta: 465,
        seguranca: 'ssl',
        login: 'email',
      },
    },
  ],
};
const CHAVE_PRONTA = {
  configured: true,
  source: 'account',
  client_id: 'x.apps.googleusercontent.com',
  callback_url: 'https://app.test/google/callback',
};
const SEM_CHAVE = {
  configured: false,
  callback_url: 'https://app.test/google/callback',
};
const erroDoServidor = (status, data) =>
  Object.assign(new Error('x'), { response: { status, data } });

let local;
beforeEach(() => {
  estado.flag = true;
  estado.caixas = [];
  estado.marca = 'Autonom.ia';
  atual.query = {};
  push.mockReset().mockImplementation(irPara);
  replace.mockReset().mockImplementation(irPara);
  EmailDescobertaAPI.descobrir.mockReset();
  EmailOauthAppAPI.get.mockReset().mockResolvedValue({ data: CHAVE_PRONTA });
  EmailOauthAppAPI.update.mockReset().mockResolvedValue({ data: {} });
  googleClient.generateAuthorization
    .mockReset()
    .mockResolvedValue({ data: { url: 'https://accounts.google.com/o' } });
  microsoftClient.generateAuthorization.mockReset().mockResolvedValue({
    data: { url: 'https://login.microsoftonline.com/o' },
  });
  WebChannel.create.mockReset();
  window.sessionStorage.clear();
  local = { href: '', origin: 'https://app.test' };
  vi.stubGlobal('location', local);
});
afterEach(() => vi.unstubAllGlobals());

describe('a pergunta', () => {
  it('confere o formato antes de perguntar ao servidor', async () => {
    const wrapper = await montar();
    await perguntar(wrapper, 'ana@loja');
    expect(EmailDescobertaAPI.descobrir).not.toHaveBeenCalled();
    expect(wrapper.text()).toContain(
      traduzir('CONECTAR_EMAIL.PERGUNTA.INVALIDO')
    );
  });

  it('sugere o domínio certo e, aceito, pergunta por ele', async () => {
    EmailDescobertaAPI.descobrir.mockResolvedValue({ data: GMAIL });
    const wrapper = await montar();
    await perguntar(wrapper, 'ana@gmial.com');
    expect(wrapper.find('[data-sugestao]').text()).toContain('ana@gmail.com');
    await wrapper.find('[data-usar-sugestao]').trigger('click');
    await flushPromises();
    expect(EmailDescobertaAPI.descobrir).toHaveBeenCalledWith('ana@gmail.com');
  });

  it('o e-mail que já é canal da conta leva ao canal, sem conectar de novo', async () => {
    estado.caixas = [
      {
        id: 9,
        name: 'Contato',
        channel_type: 'Channel::Email',
        email: 'contato@loja.com.br',
      },
    ];
    const wrapper = await montar();
    await perguntar(wrapper, 'Contato@loja.com.br');
    expect(EmailDescobertaAPI.descobrir).not.toHaveBeenCalled();
    expect(wrapper.find('[data-ja-aqui]').exists()).toBe(true);
    expect(wrapper.find('[data-abrir-canal]').attributes('data-to')).toContain(
      '"inboxId":9'
    );
  });
});

describe('Google e Microsoft', () => {
  it('com a chave pronta, entra uma vez só, com o e-mail como dica, e guarda o login na aba', async () => {
    EmailDescobertaAPI.descobrir.mockResolvedValue({ data: GOOGLE_EMPRESA });
    googleClient.generateAuthorization.mockReturnValue(new Promise(() => {}));
    const wrapper = await montar();
    await perguntar(wrapper, 'contato@loja.com.br');
    expect(wrapper.find('[data-criar-chave]').exists()).toBe(false);
    await wrapper.find('[data-entrar]').trigger('click');
    await wrapper.find('[data-entrar]').trigger('click');
    expect(googleClient.generateAuthorization).toHaveBeenCalledTimes(1);
    expect(googleClient.generateAuthorization).toHaveBeenCalledWith({
      email: 'contato@loja.com.br',
    });
  });

  it('leva ao endereço do Google e lembra qual e-mail era', async () => {
    EmailDescobertaAPI.descobrir.mockResolvedValue({ data: GOOGLE_EMPRESA });
    const wrapper = await montar();
    await perguntar(wrapper, 'contato@loja.com.br');
    await wrapper.find('[data-entrar]').trigger('click');
    await flushPromises();
    expect(local.href).toBe('https://accounts.google.com/o');
    expect(
      JSON.parse(window.sessionStorage.getItem('conectarEmail:login'))
    ).toMatchObject({ provedor: 'google', email: 'contato@loja.com.br' });
  });

  it('sem a chave, oferece criar (passo a passo ou com a IA)', async () => {
    EmailDescobertaAPI.descobrir.mockResolvedValue({ data: GOOGLE_EMPRESA });
    EmailOauthAppAPI.get.mockResolvedValue({ data: SEM_CHAVE });
    const wrapper = await montar();
    await perguntar(wrapper, 'contato@loja.com.br');
    expect(wrapper.find('[data-entrar]').exists()).toBe(false);
    await wrapper.find('[data-criar-chave]').trigger('click');
    expect(push).toHaveBeenLastCalledWith(
      expect.objectContaining({ query: { passo: 'g0' } })
    );
    await flushPromises();
    expect(wrapper.text()).toContain(traduzir('CONECTAR_EMAIL.G0.TITULO'));
  });

  it('quem não mexe nas integrações tenta entrar; sem a chave, a tela diz a quem pedir', async () => {
    EmailDescobertaAPI.descobrir.mockResolvedValue({ data: MICROSOFT });
    EmailOauthAppAPI.get.mockRejectedValue(erroDoServidor(403, {}));
    microsoftClient.generateAuthorization.mockRejectedValue(
      erroDoServidor(422, { error: 'sem_chave_da_conta' })
    );
    const wrapper = await montar();
    await perguntar(wrapper, 'contato@loja.com.br');
    await wrapper.find('[data-entrar]').trigger('click');
    await flushPromises();
    expect(wrapper.find('[data-sem-permissao]').exists()).toBe(true);
    expect(push).not.toHaveBeenCalled();
    // Um principal por tela: o pedido pronto é o caminho; o "Entrar" que acabou de falhar vira contorno.
    expect(wrapper.find('[data-entrar]').classes()).toContain('bg-n-solid-1');
  });

  it('a chave criada depois de um "sem chave" não deixa o aviso de pedir a quem administra', async () => {
    EmailDescobertaAPI.descobrir.mockResolvedValue({ data: GOOGLE_EMPRESA });
    EmailOauthAppAPI.get.mockRejectedValue(erroDoServidor(500, {}));
    googleClient.generateAuthorization.mockRejectedValueOnce(
      erroDoServidor(422, { error: 'sem_chave_da_conta' })
    );
    const wrapper = await montar();
    await perguntar(wrapper, 'contato@loja.com.br');
    await wrapper.find('[data-entrar]').trigger('click');
    await flushPromises();
    expect(atual.query).toEqual({ passo: 'g0' });
    await push({ query: { passo: 'g5' } });
    await flushPromises();
    await wrapper
      .find('[data-campo="client-id"] input')
      .setValue('1-a.apps.googleusercontent.com');
    await wrapper
      .find('[data-campo="client-secret"] input')
      .setValue('segredo');
    await wrapper.find('[data-colar-chave]').trigger('submit');
    await flushPromises();
    expect(atual.query).toEqual({ passo: 'g6' });
    expect(wrapper.find('[data-entrar]').exists()).toBe(true);
    expect(
      wrapper.find('[data-botao-de-entrar] [data-sem-permissao]').exists()
    ).toBe(false);
  });

  it('o Outlook pessoal explica e leva à equipe', async () => {
    EmailDescobertaAPI.descobrir.mockResolvedValue({
      data: { ...MICROSOFT, conta: 'pessoal' },
    });
    const wrapper = await montar();
    await perguntar(wrapper, 'ana@hotmail.com');
    expect(wrapper.find('[data-outlook-pessoal]').exists()).toBe(true);
    expect(wrapper.find('[data-pedir-ajuda]').exists()).toBe(true);
  });
});

describe('com senha', () => {
  const senha = async wrapper => {
    await wrapper.find('[data-campo="senha"] input').setValue('segredo');
    await wrapper.find('[data-conectar-com-senha] form').trigger('submit');
    await flushPromises();
  };

  it('tenta o próximo servidor quando um não responde e explica a senha recusada', async () => {
    EmailDescobertaAPI.descobrir.mockResolvedValue({ data: LOCAWEB });
    WebChannel.create
      .mockRejectedValueOnce(
        erroDoServidor(422, { codigo: 'entrada_servidor' })
      )
      .mockRejectedValueOnce(erroDoServidor(422, { codigo: 'entrada_senha' }));
    const wrapper = await montar();
    await perguntar(wrapper, 'contato@loja.com.br');
    expect(wrapper.text()).toContain(
      traduzir('CONECTAR_EMAIL.SENHA.PROVEDOR', { nome: 'Locaweb' })
    );
    await senha(wrapper);
    expect(WebChannel.create).toHaveBeenCalledTimes(2);
    expect(wrapper.find('[data-motivo="entrada_senha"]').text()).toContain(
      traduzir('CONECTAR_EMAIL.ERRO_SENHA.RECUSOU', { nome: 'Locaweb' })
    );
  });

  it('não tenta outro servidor com a senha recusada', async () => {
    EmailDescobertaAPI.descobrir.mockResolvedValue({ data: LOCAWEB });
    WebChannel.create.mockRejectedValue(
      erroDoServidor(422, { codigo: 'entrada_senha' })
    );
    const wrapper = await montar();
    await perguntar(wrapper, 'contato@loja.com.br');
    await senha(wrapper);
    expect(WebChannel.create).toHaveBeenCalledTimes(1);
  });

  it('o e-mail de outra conta do painel leva à equipe', async () => {
    EmailDescobertaAPI.descobrir.mockResolvedValue({ data: LOCAWEB });
    WebChannel.create.mockRejectedValue(
      erroDoServidor(422, { codigo: 'email_ja_conectado' })
    );
    const wrapper = await montar();
    await perguntar(wrapper, 'contato@loja.com.br');
    await senha(wrapper);
    expect(wrapper.find('[data-motivo="email_ja_conectado"]').text()).toContain(
      traduzir('CONECTAR_EMAIL.EM_OUTRA_CONTA.BOTAO')
    );
  });

  it('o servidor que o painel não aceita: um motivo só, sem tentar o próximo, e o painel técnico aberto', async () => {
    EmailDescobertaAPI.descobrir.mockResolvedValue({ data: LOCAWEB });
    WebChannel.create.mockRejectedValue(
      erroDoServidor(422, { codigo: 'servidor_recusado' })
    );
    const wrapper = await montar();
    await perguntar(wrapper, 'contato@loja.com.br');
    await senha(wrapper);
    expect(WebChannel.create).toHaveBeenCalledTimes(1);
    const aviso = wrapper.find('[data-motivo="servidor_recusado"]');
    expect(aviso.text()).toContain(
      traduzir('CONECTAR_EMAIL.ERRO_SENHA.RECUSADO.TITULO')
    );
    expect(aviso.find('[data-pedir-ajuda-a-equipe]').exists()).toBe(true);
  });

  it('senha de app: a dica e o erro falam da senha de app, não da senha normal', async () => {
    EmailDescobertaAPI.descobrir.mockResolvedValue({ data: YAHOO });
    WebChannel.create.mockRejectedValue(
      erroDoServidor(422, { codigo: 'entrada_senha' })
    );
    const wrapper = await montar();
    await perguntar(wrapper, 'ana@yahoo.com');
    expect(wrapper.find('[data-dica-da-senha]').text()).toBe(
      traduzir('CONECTAR_EMAIL.SENHA_DE_APP.DICA')
    );
    await senha(wrapper);
    expect(wrapper.find('[data-recusou-senha-de-app]').exists()).toBe(true);
  });

  it('o e-mail em outra conta tira o Conectar e oferece usar outro e-mail', async () => {
    EmailDescobertaAPI.descobrir.mockResolvedValue({ data: LOCAWEB });
    WebChannel.create.mockRejectedValue(
      erroDoServidor(422, { codigo: 'email_ja_conectado' })
    );
    const wrapper = await montar();
    await perguntar(wrapper, 'contato@loja.com.br');
    await senha(wrapper);
    expect(wrapper.find('[data-conectar]').exists()).toBe(false);
    expect(wrapper.find('[data-campo="senha"]').exists()).toBe(false);
    expect(wrapper.find('[data-tecnico]').exists()).toBe(false);
    await wrapper.find('[data-outro-email]').trigger('click');
    await flushPromises();
    expect(wrapper.find('[data-conectar-com-senha]').exists()).toBe(false);
    expect(wrapper.find('[data-campo="email"] input').element.value).toBe('');
  });

  it('conectou: segue para Quem atende com o canal novo', async () => {
    EmailDescobertaAPI.descobrir.mockResolvedValue({ data: LOCAWEB });
    WebChannel.create.mockResolvedValue({
      data: { id: 77, channel_type: 'Channel::Email' },
    });
    const wrapper = await montar();
    await perguntar(wrapper, 'contato@loja.com.br');
    await senha(wrapper);
    expect(WebChannel.create.mock.calls[0][0].channel).toMatchObject({
      imap_address: 'email-ssl.com.br',
      imap_password: 'segredo',
    });
    expect(push).toHaveBeenCalledWith({
      name: 'settings_inboxes_quem_atende',
      params: { accountId: '7', inbox_id: 77 },
    });
  });

  it('sem a senha, diz o que falta e não pergunta ao servidor', async () => {
    EmailDescobertaAPI.descobrir.mockResolvedValue({ data: LOCAWEB });
    const wrapper = await montar();
    await perguntar(wrapper, 'contato@loja.com.br');
    await wrapper.find('[data-conectar-com-senha] form').trigger('submit');
    expect(WebChannel.create).not.toHaveBeenCalled();
    expect(wrapper.text()).toContain(
      traduzir('CONECTAR_EMAIL.SENHA.FALTA_SENHA')
    );
  });
});

describe('a volta do login', () => {
  beforeEach(() => {
    guardarEmail({ email: 'ana@gmail.com', descoberta: GMAIL });
  });

  it('a caixinha que faltou: explica e deixa entrar de novo', async () => {
    lembrarLogin({ provedor: 'google', email: 'ana@gmail.com' });
    atual.query = { oauth_error: 'gmail_sem_permissao' };
    const wrapper = await montar();
    expect(replace).toHaveBeenCalledWith(
      expect.objectContaining({
        query: {
          passo: 'erro',
          motivo: 'faltou_permissao',
          erro: 'gmail_sem_permissao',
        },
      })
    );
    expect(wrapper.find('[data-caixinha]').exists()).toBe(true);
    expect(wrapper.find('[data-entrar]').exists()).toBe(true);
    expect(window.sessionStorage.getItem('conectarEmail:login')).toBeNull();
  });

  it('o erro da chave cai no passo do guia que conserta', async () => {
    lembrarLogin({ provedor: 'google', email: 'ana@gmail.com' });
    atual.query = { oauth_error: 'redirect_uri_mismatch' };
    const wrapper = await montar();
    expect(atual.query).toMatchObject({ passo: 'ge2' });
    expect(wrapper.find('[data-campo-de-copiar]').text()).toContain(
      'https://app.test/google/callback'
    );
  });

  it('voltou sem terminar: o código que apareceu no Google leva ao conserto dele', async () => {
    lembrarLogin({ provedor: 'google', email: 'ana@gmail.com' });
    const wrapper = await montar();
    expect(atual.query).toEqual({ passo: 'voltou' });
    await wrapper.find('[data-codigo="client_user_mismatch"]').trigger('click');
    expect(push).toHaveBeenLastCalledWith(
      expect.objectContaining({ query: { passo: 'ge7' } })
    );
  });

  it('a recusa da aprovação do administrador tem o texto dela', async () => {
    guardarEmail({ email: 'ana@loja.com.br', descoberta: MICROSOFT });
    lembrarLogin({
      provedor: 'microsoft',
      email: 'ana@loja.com.br',
      aprovacao: true,
    });
    atual.query = { oauth_error: 'access_denied' };
    const wrapper = await montar();
    expect(wrapper.find('[data-erro-do-login]').attributes('data-motivo')).toBe(
      'recusou_aprovacao'
    );
  });

  it('a aprovação concluída leva a entrar com o e-mail dos clientes', async () => {
    guardarEmail({ email: 'ana@loja.com.br', descoberta: MICROSOFT });
    atual.query = { oauth_aviso: 'admin_consent' };
    const wrapper = await montar();
    expect(atual.query).toEqual({ passo: 'aprovado' });
    expect(wrapper.text()).toContain(
      traduzir('CONECTAR_EMAIL.APROVADO.TITULO', { app: 'Autonomia' })
    );
    expect(wrapper.find('[data-entrar]').exists()).toBe(true);
  });
});

describe('o guia da chave', () => {
  it('Google: confere o ID e salva a chave', async () => {
    guardarEmail({ email: 'contato@loja.com.br', descoberta: GOOGLE_EMPRESA });
    EmailOauthAppAPI.get.mockResolvedValue({ data: SEM_CHAVE });
    atual.query = { passo: 'g5' };
    const wrapper = await montar();
    await wrapper
      .find('[data-campo="client-id"] input')
      .setValue('GOCSPX-trocado');
    await wrapper
      .find('[data-campo="client-secret"] input')
      .setValue('segredo');
    await wrapper.find('[data-colar-chave]').trigger('submit');
    expect(EmailOauthAppAPI.update).not.toHaveBeenCalled();
    expect(wrapper.text()).toContain(traduzir('CONECTAR_EMAIL.G5.ID_ERRADO'));
    await wrapper
      .find('[data-campo="client-id"] input')
      .setValue('1-a.apps.googleusercontent.com');
    await wrapper.find('[data-colar-chave]').trigger('submit');
    await flushPromises();
    expect(EmailOauthAppAPI.update).toHaveBeenCalledWith('google', {
      clientId: '1-a.apps.googleusercontent.com',
      clientSecret: 'segredo',
    });
    expect(atual.query).toEqual({ passo: 'g6' });
  });

  it('Gmail pessoal: o Google Cloud abre na conta do próprio Gmail', async () => {
    guardarEmail({ email: 'ana@gmail.com', descoberta: GMAIL });
    atual.query = { passo: 'g1' };
    const wrapper = await montar();
    expect(wrapper.find('[data-abrir-console]').attributes('href')).toContain(
      'authuser=ana%40gmail.com'
    );
    expect(wrapper.text()).toContain(
      traduzir('CONECTAR_EMAIL.G1.A_PESSOAL', { email: 'ana@gmail.com' })
    );
  });

  it('Microsoft: os dois códigos iguais não passam, e o segredo que parece ID avisa', async () => {
    guardarEmail({ email: 'contato@loja.com.br', descoberta: MICROSOFT });
    EmailOauthAppAPI.get.mockResolvedValue({
      data: {
        configured: false,
        callback_url: 'https://app.test/microsoft/callback',
      },
    });
    atual.query = { passo: 'm2' };
    const wrapper = await montar();
    const guid = '6731de76-14a6-49ae-97bc-6eba6914391e';
    await wrapper.find('[data-campo="client-id"] input').setValue(guid);
    await wrapper.find('[data-campo="tenant-id"] input').setValue(guid);
    await wrapper.find('[data-dois-codigos]').trigger('submit');
    expect(wrapper.text()).toContain(traduzir('CONECTAR_EMAIL.M2.IGUAIS'));
    await wrapper
      .find('[data-campo="tenant-id"] input')
      .setValue('11111111-2222-3333-4444-555555555555');
    await wrapper.find('[data-dois-codigos]').trigger('submit');
    expect(atual.query).toEqual({ passo: 'm3' });
    await flushPromises();
    await wrapper
      .find('[data-campo="segredo"] input')
      .setValue('aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee');
    await wrapper.find('[data-colar-segredo]').trigger('submit');
    expect(EmailOauthAppAPI.update).not.toHaveBeenCalled();
    expect(wrapper.text()).toContain(traduzir('CONECTAR_EMAIL.M3.PARECE_ID'));
    await wrapper.find('[data-campo="segredo"] input').setValue('Abc8Q~valor');
    await wrapper.find('[data-colar-segredo]').trigger('submit');
    await flushPromises();
    expect(EmailOauthAppAPI.update).toHaveBeenCalledWith(
      'microsoft',
      expect.objectContaining({
        clientId: guid,
        tenantId: '11111111-2222-3333-4444-555555555555',
        clientSecret: 'Abc8Q~valor',
        segredoVenceEstimado: false,
      })
    );
    expect(atual.query).toEqual({ passo: 'm4' });
  });

  it('Microsoft: o link da aprovação vai pronto para quem administra', async () => {
    guardarEmail({ email: 'contato@loja.com.br', descoberta: MICROSOFT });
    microsoftClient.generateAuthorization.mockResolvedValue({
      data: {
        url: 'https://login.microsoftonline.com/t/v2.0/adminconsent?x=1',
      },
    });
    atual.query = { passo: 'm4' };
    const wrapper = await montar();
    await wrapper.find('[data-quem="outra"] input').setValue(true);
    await flushPromises();
    expect(microsoftClient.generateAuthorization).toHaveBeenCalledWith({
      aprovacao: true,
    });
    expect(wrapper.find('[data-texto-do-pedido]').text()).toContain(
      traduzir('CONECTAR_EMAIL.M4.LINK_NA_PREVIA')
    );
    const whatsapp = wrapper.find('[data-mandar-whatsapp]').attributes('href');
    expect(whatsapp).toContain('https://wa.me/?text=');
    expect(decodeURIComponent(whatsapp)).toContain('adminconsent?x=1');
  });
});

it('a instrução da IA tem o endereço de retorno e manda parar antes do último clique', async () => {
  guardarEmail({ email: 'ana@gmail.com', descoberta: GMAIL });
  atual.query = { passo: 'x0' };
  const wrapper = await montar();
  const instrucao = wrapper.find('[data-instrucao]').text();
  // A instrução é copiada e lida como está: nenhum espaço do template na borda.
  const bruto = wrapper.find('[data-instrucao]').element.textContent;
  expect(bruto).toBe(bruto.trim());
  expect(instrucao).toContain('https://app.test/google/callback');
  expect(instrucao).toContain('Pessoal');
  expect(instrucao).toContain(
    traduzir('CONECTAR_EMAIL.IA.INSTRUCAO.R5_GOOGLE')
  );
});
