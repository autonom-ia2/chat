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
  caixas_com_a_chave: 2,
  nomes_das_caixas: ['Suporte', 'Vendas'],
  chave_salva_em: '2026-11-02',
};
// #3793: a chave salva na conta que nunca conectou um e-mail (o teste antigo, em teste no Google).
const CHAVE_NUNCA_USADA = {
  ...CHAVE_PRONTA,
  caixas_com_a_chave: 0,
  nomes_das_caixas: [],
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

describe('a chave que nunca conectou um e-mail (#3793)', () => {
  it('tenta direto com a chave nunca usada, com a data dela, e as outras opções mostram o ID salvo e criar a chave nova', async () => {
    EmailDescobertaAPI.descobrir.mockResolvedValue({ data: GOOGLE_EMPRESA });
    EmailOauthAppAPI.get.mockResolvedValue({ data: CHAVE_NUNCA_USADA });
    const wrapper = await montar();
    await perguntar(wrapper, 'contato@loja.com.br');
    expect(wrapper.find('[data-chave-a-conferir]').exists()).toBe(true);
    expect(wrapper.find('[data-chave-a-conferir]').text()).toContain(
      '2 de novembro de 2026'
    );
    expect(wrapper.find('[data-entrar]').text()).toContain(
      traduzir('CONECTAR_EMAIL.CONFERIR.TENTAR')
    );
    await wrapper.find('[data-conferir-chave]').trigger('click');
    expect(atual.query).toEqual({ passo: 'gc' });
    await flushPromises();
    expect(wrapper.find('[data-campo-de-copiar]').text()).toContain(
      'x.apps.googleusercontent.com'
    );
    expect(wrapper.text()).toContain(traduzir('CONECTAR_EMAIL.GC.B'));
    expect(
      wrapper
        .findAll('[data-abrir-console]')
        .map(link => link.attributes('href'))
    ).toContain('https://console.cloud.google.com/auth/audience');
    expect(wrapper.text()).toContain('2 de novembro de 2026');
    expect(wrapper.find('[data-entrar]').text()).toContain(
      traduzir('CONECTAR_EMAIL.CONFERIR.TENTAR')
    );
    // O que conferir no console fica recolhido, para quem cuida da chave.
    expect(wrapper.find('[data-conferir-no-console]').attributes('open')).toBe(
      undefined
    );
    await wrapper.find('[data-criar-chave]').trigger('click');
    expect(atual.query).toEqual({ passo: 'g0' });
    await flushPromises();
    // Nenhum e-mail entrou com a chave: trocar não afeta ninguém.
    expect(wrapper.find('[data-aviso-da-troca]').exists()).toBe(false);
  });

  it('Tentar com esta chave entra com o Google', async () => {
    guardarEmail({ email: 'contato@loja.com.br', descoberta: GOOGLE_EMPRESA });
    EmailOauthAppAPI.get.mockResolvedValue({ data: CHAVE_NUNCA_USADA });
    atual.query = { passo: 'gc' };
    const wrapper = await montar();
    await wrapper.find('[data-entrar]').trigger('click');
    await flushPromises();
    expect(googleClient.generateAuthorization).toHaveBeenCalledWith({
      email: 'contato@loja.com.br',
    });
  });

  it('Microsoft: a conferida mostra o ID do app e o do diretório', async () => {
    EmailDescobertaAPI.descobrir.mockResolvedValue({ data: MICROSOFT });
    EmailOauthAppAPI.get.mockResolvedValue({
      data: {
        ...CHAVE_NUNCA_USADA,
        client_id: '11111111-2222-3333-4444-555555555555',
        tenant_id: '66666666-7777-8888-9999-000000000000',
      },
    });
    const wrapper = await montar();
    await perguntar(wrapper, 'contato@loja.com.br');
    await wrapper.find('[data-conferir-chave]').trigger('click');
    expect(atual.query).toEqual({ passo: 'mc' });
    await flushPromises();
    const copiados = wrapper
      .findAll('[data-campo-de-copiar]')
      .map(campo => campo.text());
    expect(copiados.join(' ')).toContain(
      '11111111-2222-3333-4444-555555555555'
    );
    expect(copiados.join(' ')).toContain(
      '66666666-7777-8888-9999-000000000000'
    );
  });

  it('a chave que a pessoa acabou de salvar pelo guia não pede conferida', async () => {
    guardarEmail({ email: 'contato@loja.com.br', descoberta: GOOGLE_EMPRESA });
    EmailOauthAppAPI.get.mockResolvedValue({ data: CHAVE_NUNCA_USADA });
    atual.query = { passo: 'g5' };
    const wrapper = await montar();
    await wrapper
      .find('[data-campo="client-id"] input')
      .setValue('2-b.apps.googleusercontent.com');
    await wrapper
      .find('[data-campo="client-secret"] input')
      .setValue('segredo');
    await wrapper.find('[data-colar-chave]').trigger('submit');
    await flushPromises();
    expect(atual.query).toEqual({ passo: 'g6' });
    await push({ query: {} });
    await flushPromises();
    expect(wrapper.find('[data-chave-a-conferir]').exists()).toBe(false);
    expect(wrapper.find('[data-entrar]').exists()).toBe(true);
    // Se a volta do login falhar, a chave recém-salva ainda é a suspeita: a lista de erros vem primeiro.
    lembrarLogin({ provedor: 'google', email: 'contato@loja.com.br' });
    await push({ query: { passo: 'voltou' } });
    await flushPromises();
    expect(wrapper.find('[data-nao-apareceu-erro]').exists()).toBe(true);
  });

  it('quem não lê a chave e a conta tem uma nunca usada: tenta primeiro, e o pedido para conferir antes fica recolhido', async () => {
    EmailDescobertaAPI.descobrir.mockResolvedValue({
      data: { ...GOOGLE_EMPRESA, chave_nunca_usada: true },
    });
    EmailOauthAppAPI.get.mockRejectedValue(erroDoServidor(403, {}));
    const wrapper = await montar();
    await perguntar(wrapper, 'contato@loja.com.br');
    expect(wrapper.find('[data-pedir-conferida]').exists()).toBe(true);
    expect(wrapper.find('[data-entrar]').classes()).not.toContain(
      'bg-n-solid-1'
    );
    expect(wrapper.find('[data-pedir-antes]').attributes('open')).toBe(
      undefined
    );
    expect(wrapper.find('[data-texto-do-pedido]').text()).toContain(
      'contato@loja.com.br'
    );
  });

  it('a chave em teste no Gmail pessoal: o conserto é publicar a chave, e criar outra fica de alternativa', async () => {
    guardarEmail({ email: 'ana@gmail.com', descoberta: GMAIL });
    EmailOauthAppAPI.get.mockResolvedValue({ data: CHAVE_NUNCA_USADA });
    atual.query = { passo: 'ge8' };
    const wrapper = await montar();
    expect(wrapper.find('[data-publicar-chave]').text()).toContain(
      traduzir('CONECTAR_EMAIL.GE8.B_PESSOAL')
    );
    expect(wrapper.find('[data-entrar]').classes()).not.toContain(
      'bg-n-solid-1'
    );
    expect(wrapper.find('[data-arrumar-no-console]').exists()).toBe(false);
    await wrapper.find('[data-criar-chave]').trigger('click');
    expect(atual.query).toEqual({ passo: 'g0' });
  });

  it('Gmail pessoal sem acesso às integrações: os passos de publicar continuam, e salvar uma chave nova vira o pedido', async () => {
    guardarEmail({ email: 'ana@gmail.com', descoberta: GMAIL });
    EmailOauthAppAPI.get.mockRejectedValue(erroDoServidor(403, {}));
    atual.query = { passo: 'ge8' };
    const wrapper = await montar();
    expect(wrapper.find('[data-publicar-chave]').exists()).toBe(true);
    expect(wrapper.find('[data-pedir-a-chave]').attributes('open')).toBe(
      undefined
    );
    expect(wrapper.find('[data-criar-chave]').exists()).toBe(false);
  });

  it('a chave em teste, para quem não lê a chave: o pedido pronto no lugar de criar', async () => {
    guardarEmail({
      email: 'contato@loja.com.br',
      descoberta: { ...GOOGLE_EMPRESA, chave_nunca_usada: true },
    });
    EmailOauthAppAPI.get.mockRejectedValue(erroDoServidor(403, {}));
    atual.query = { passo: 'ge8' };
    const wrapper = await montar();
    expect(wrapper.find('[data-pedir-a-chave]').exists()).toBe(true);
    expect(wrapper.find('[data-criar-chave]').exists()).toBe(false);
  });

  it('voltou do Google sem terminar: o 403 da chave em teste leva a criar a chave da empresa', async () => {
    guardarEmail({ email: 'contato@loja.com.br', descoberta: GOOGLE_EMPRESA });
    EmailOauthAppAPI.get.mockResolvedValue({ data: CHAVE_NUNCA_USADA });
    lembrarLogin({ provedor: 'google', email: 'contato@loja.com.br' });
    const wrapper = await montar();
    expect(atual.query).toEqual({ passo: 'voltou' });
    expect(wrapper.text()).toContain(
      traduzir('CONECTAR_EMAIL.VOLTOU.DICA_GOOGLE')
    );
    // Com a chave nunca usada, entrar de novo repetiria o bloqueio: fica de contorno, depois da lista.
    expect(wrapper.findAll('[data-entrar]')).toHaveLength(1);
    expect(wrapper.find('[data-entrar]').classes()).toContain('bg-n-solid-1');
    await wrapper.find('[data-codigo="access_denied"]').trigger('click');
    expect(atual.query).toEqual({ passo: 'ge8' });
    await flushPromises();
    expect(wrapper.text()).toContain(
      traduzir('CONECTAR_EMAIL.GE8.TEXTO', { email: 'contato@loja.com.br' })
    );
    expect(wrapper.find('[data-entrar]').classes()).toContain('bg-n-solid-1');
    await wrapper.find('[data-criar-chave]').trigger('click');
    expect(atual.query).toEqual({ passo: 'g0' });
  });

  it('voltou sem terminar com a chave que já funcionou: entrar de novo continua o principal', async () => {
    guardarEmail({ email: 'contato@loja.com.br', descoberta: GOOGLE_EMPRESA });
    lembrarLogin({ provedor: 'google', email: 'contato@loja.com.br' });
    const wrapper = await montar();
    expect(wrapper.find('[data-entrar]').classes()).not.toContain(
      'bg-n-solid-1'
    );
    expect(wrapper.find('[data-nao-apareceu-erro]').exists()).toBe(false);
  });
});

describe('trocar a chave (#3793)', () => {
  it('com a chave que já conectou e-mails, o caminho discreto abre o guia com o aviso das outras caixas', async () => {
    EmailDescobertaAPI.descobrir.mockResolvedValue({ data: GOOGLE_EMPRESA });
    const wrapper = await montar();
    await perguntar(wrapper, 'contato@loja.com.br');
    expect(wrapper.find('[data-entrar]').exists()).toBe(true);
    await wrapper.find('[data-trocar-chave] button').trigger('click');
    expect(atual.query).toEqual({ passo: 'g0' });
    await flushPromises();
    expect(wrapper.find('[data-aviso-da-troca]').text()).toContain(
      traduzir('CONECTAR_EMAIL.CONFERIR.TROCA_VARIAS_TITULO', { n: 2 })
    );
    expect(wrapper.find('[data-aviso-da-troca]').text()).toContain(
      'Suporte e Vendas'
    );
  });

  it('no passo de colar, o aviso e o botão Trocar a chave só aparecem com outro ID', async () => {
    guardarEmail({ email: 'contato@loja.com.br', descoberta: GOOGLE_EMPRESA });
    atual.query = { passo: 'g5' };
    const wrapper = await montar();
    expect(wrapper.find('[data-aviso-da-troca]').exists()).toBe(false);
    expect(wrapper.find('[data-salvar-chave]').text()).toContain(
      traduzir('CONECTAR_EMAIL.G5.SALVAR')
    );
    await wrapper
      .find('[data-campo="client-id"] input')
      .setValue('2-b.apps.googleusercontent.com');
    expect(wrapper.find('[data-aviso-da-troca]').exists()).toBe(true);
    expect(wrapper.find('[data-salvar-chave]').text()).toContain(
      traduzir('CONECTAR_EMAIL.CONFERIR.TROCAR_SALVAR')
    );
    await wrapper.find('[data-manter-chave]').trigger('click');
    expect(atual.query).toEqual({});
    expect(EmailOauthAppAPI.update).not.toHaveBeenCalled();
  });

  it('quem não mexe nas integrações não vê o caminho de trocar', async () => {
    EmailDescobertaAPI.descobrir.mockResolvedValue({ data: GOOGLE_EMPRESA });
    EmailOauthAppAPI.get.mockRejectedValue(erroDoServidor(403, {}));
    const wrapper = await montar();
    await perguntar(wrapper, 'contato@loja.com.br');
    expect(wrapper.find('[data-entrar]').exists()).toBe(true);
    expect(wrapper.find('[data-trocar-chave]').exists()).toBe(false);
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

  // #3793: quem toca em Cancelar na tela do Google volta pelo retorno com access_denied.
  it('o consentimento recusado no Google explica e deixa entrar de novo', async () => {
    lembrarLogin({ provedor: 'google', email: 'ana@gmail.com' });
    atual.query = { oauth_error: 'access_denied' };
    const wrapper = await montar();
    expect(wrapper.find('[data-erro-do-login]').attributes('data-motivo')).toBe(
      'cancelado'
    );
    expect(wrapper.text()).toContain(
      traduzir('CONECTAR_EMAIL.LOGIN.CANCELADO.TEXTO_GOOGLE_PESSOAL', {
        app: 'Autonomia',
      })
    );
    expect(wrapper.find('[data-entrar]').exists()).toBe(true);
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

  it('Gmail pessoal: a chave nasce Externo e é publicada, e o aviso do app não verificado vem antes de entrar', async () => {
    guardarEmail({ email: 'ana@gmail.com', descoberta: GMAIL });
    atual.query = { passo: 'g3' };
    const wrapper = await montar();
    expect(wrapper.text()).toContain(traduzir('CONECTAR_EMAIL.G3.C_PESSOAL'));
    expect(wrapper.text()).toContain(traduzir('CONECTAR_EMAIL.G3.F_PESSOAL'));
    expect(
      wrapper
        .findAll('[data-abrir-console]')
        .map(botao => botao.attributes('href'))
        .some(href => href.includes('/auth/audience'))
    ).toBe(true);
    // O aviso do app não verificado vem logo antes de entrar (g6), que é quando o Google o mostra.
    await push({ query: { passo: 'g6' } });
    await flushPromises();
    expect(wrapper.find('[data-aviso-nao-verificado]').exists()).toBe(true);
  });

  it('Google Workspace: o passo 3 não muda (Interno, sem publicar)', async () => {
    guardarEmail({ email: 'contato@loja.com.br', descoberta: GOOGLE_EMPRESA });
    atual.query = { passo: 'g3' };
    const wrapper = await montar();
    expect(wrapper.text()).not.toContain(
      traduzir('CONECTAR_EMAIL.G3.F_PESSOAL')
    );
    expect(wrapper.find('[data-aviso-nao-verificado]').exists()).toBe(false);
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
  expect(instrucao).toContain('Externo');
  expect(instrucao).toContain('Publicar app');
  expect(instrucao).toContain(
    traduzir('CONECTAR_EMAIL.IA.INSTRUCAO.R5_GOOGLE')
  );
});
