import { mount, flushPromises } from '@vue/test-utils';
import ColocarNoSite from '../ColocarNoSite.vue';
import {
  INTERVALO_DO_SINAL,
  INTERVALO_LENTO_DO_SINAL,
  JANELA_DO_SINAL,
} from '../useSinalDoSite';
import {
  INTERVALO_DA_CONFERENCIA,
  PRAZO_DA_CONFERENCIA,
} from '../useConferenciaDoSite';
import { criarLoja, global, destino } from '../../specs/apoio';

// #3910 — Conectar, parte 2 do chat do site: o código chegar ao site. Uma ação principal (mandar pelo WhatsApp), nada
// gira antes de mandar, e a tela consulta o sinal do chat (#3687): a cada 10 s com a aba à vista, por 15 minutos, de novo
// ao voltar para a aba, e nada depois de sair. Visto no mesmo site, fica verde; em outro, pergunta.

vi.mock('vue-i18n', async () => {
  const { traduzir } = await import('../../specs/apoio');
  return {
    useI18n: () => ({ t: traduzir, locale: { value: 'pt_BR' } }),
    I18nT: {
      props: ['keypath'],
      setup:
        (props, { slots }) =>
        () => [
          traduzir(props.keypath, { titulo: '', fimDaPagina: '' }),
          slots.titulo?.(),
          slots.fimDaPagina?.(),
        ],
    },
  };
});

const { rota, abrirEmail, copiar, pedir, consultar } = vi.hoisted(() => ({
  rota: {
    name: 'settings_inboxes_conectar',
    params: { accountId: '7', inbox_id: '51' },
    query: {},
  },
  abrirEmail: vi.fn(),
  copiar: vi.fn(),
  pedir: vi.fn(),
  consultar: vi.fn(),
}));
vi.mock('dashboard/api/inboxes', () => ({
  default: {
    conferirSite: id => pedir(id),
    conferenciaDoSite: id => consultar(id),
  },
}));
vi.mock('vue-router', () => ({
  useRoute: () => rota,
  useRouter: () => ({ push: vi.fn(), replace: vi.fn() }),
}));
vi.mock('../../../adicionar/abrirEmail', () => ({
  abrirEmail: endereco => abrirEmail(endereco),
}));
vi.mock('shared/helpers/clipboard', () => ({
  copyTextToClipboard: texto => copiar(texto),
}));

const CODIGO = '<script>chat()</script>';
const SITE = {
  id: 51,
  name: 'Loja',
  channel_type: 'Channel::WebWidget',
  website_url: 'https://lojaexemplo.com.br',
  web_widget_script: CODIGO,
};
const agora = () => Math.floor(Date.now() / 1000);

const sinal = vi.fn();
const salvar = vi.fn();
// Montada no documento, a tela ouve a troca de aba: cada teste desmonta as suas.
let montadas = [];
const montar = (inbox = SITE) => {
  const wrapper = mount(ColocarNoSite, {
    attachTo: document.body,
    props: { inbox },
    global: global(
      criarLoja(
        {},
        {
          'inboxes/atualizarSinalDoSite': (_contexto, id) => sinal(id),
          'inboxes/updateInbox': (_contexto, dados) => salvar(dados),
        }
      )
    ),
  });
  montadas.push(wrapper);
  return wrapper;
};

let aba = 'visible';
const mudarAba = estado => {
  aba = estado;
  document.dispatchEvent(new Event('visibilitychange'));
};
const abriuNoWhatsapp = () =>
  decodeURIComponent(window.open.mock.calls.at(-1)[0].split('text=')[1]);

beforeAll(() => {
  Object.defineProperty(document, 'visibilityState', {
    configurable: true,
    get: () => aba,
  });
});
beforeEach(() => {
  aba = 'visible';
  rota.query = {};
  window.open = vi.fn();
  sinal.mockReset().mockResolvedValue();
  salvar.mockReset().mockResolvedValue();
  copiar.mockReset().mockResolvedValue();
  abrirEmail.mockReset();
  // Sem resposta do servidor, a tela fica com o texto de sempre: é assim nos testes que não falam da conferência.
  pedir.mockReset().mockRejectedValue(new Error('sem rede'));
  consultar.mockReset().mockRejectedValue(new Error('sem rede'));
});
afterEach(() => {
  montadas.forEach(wrapper => wrapper.unmount());
  montadas = [];
  vi.useRealTimers();
});

describe('ColocarNoSite: mandar o código', () => {
  it('começa com uma ação principal, sem espera, e manda pelo WhatsApp a mensagem com o código', async () => {
    const wrapper = montar();
    expect(wrapper.find('[data-mandar-pelo-whatsapp]').exists()).toBe(true);
    expect(wrapper.find('[data-espera]').exists()).toBe(false);
    expect(wrapper.find('[data-continuar]').exists()).toBe(false);

    await wrapper.find('[data-mandar-pelo-whatsapp]').trigger('click');
    const mensagem = abriuNoWhatsapp();
    expect(mensagem).toContain(CODIGO);
    expect(mensagem).toContain('Se o site já tiver outro chat, tire o antigo.');
    expect(wrapper.find('[data-mandado]').text()).toContain(
      'Mandado pelo WhatsApp'
    );
    expect(wrapper.find('[data-espera]').text()).toContain(
      'O chat ainda não apareceu em lojaexemplo.com.br'
    );
    expect(destino(wrapper.find('[data-continuar]'))).toEqual({
      name: 'settings_inboxes_quem_atende',
      params: { accountId: '7', inbox_id: '51' },
      query: { site: 'whatsapp' },
    });
  });

  it('por e-mail: confere o endereço e abre o e-mail da pessoa com a mensagem', async () => {
    const wrapper = montar();
    await wrapper.find('[data-mandar-por-email]').trigger('click');
    await wrapper.find('[data-email-de-quem] input').setValue('site@');
    await wrapper.find('[data-modo-email]').trigger('submit');
    expect(wrapper.find('[data-email-de-quem] [role="alert"]').exists()).toBe(
      true
    );
    expect(abrirEmail).not.toHaveBeenCalled();

    await wrapper
      .find('[data-email-de-quem] input')
      .setValue('site@lojaexemplo.com.br');
    await wrapper.find('[data-modo-email]').trigger('submit');
    expect(abrirEmail.mock.calls[0][0]).toContain(
      'mailto:site@lojaexemplo.com.br?subject='
    );
    expect(wrapper.find('[data-mandado]').text()).toContain(
      'Abrimos o seu e-mail para site@lojaexemplo.com.br'
    );
  });

  it('copiar bloqueado: o aviso entra abaixo do botão e leva o código ao e-mail da própria pessoa', async () => {
    copiar.mockRejectedValue(new Error('bloqueado'));
    const rolou = vi.fn();
    Element.prototype.scrollIntoView = rolou;
    const wrapper = montar();
    await wrapper.find('[data-copiar-codigo]').trigger('click');
    await flushPromises();
    const aviso = wrapper.find('[data-nao-copiou]');
    expect(aviso.find('[role="alert"]').exists()).toBe(true);
    expect(rolou).toHaveBeenCalled();
    await wrapper.find('[data-mandar-para-mim]').trigger('click');
    expect(abrirEmail.mock.calls[0][0]).toContain('mailto:?subject=');
    await wrapper.find('[data-mostrar-codigo]').trigger('click');
    expect(wrapper.find('[data-codigo-inteiro]').text()).toBe(CODIGO);
  });

  it('do Pronto, "Eu mesmo coloco" chega nos três passos', () => {
    rota.query = { modo: 'eu' };
    const wrapper = montar();
    expect(wrapper.find('[data-tres-passos]').exists()).toBe(true);
  });
});

describe('ColocarNoSite: o sinal do site', () => {
  it('visto no mesmo site (www não conta): fica verde e leva a Quem atende', () => {
    const wrapper = montar({
      ...SITE,
      site_last_seen_at: agora(),
      site_last_seen_origin: 'https://www.lojaexemplo.com.br',
    });
    expect(wrapper.find('[data-apareceu]').exists()).toBe(true);
    expect(destino(wrapper.find('[data-escolher-quem-atende]')).name).toBe(
      'settings_inboxes_quem_atende'
    );
    expect(wrapper.find('[data-mandar-pelo-whatsapp]').exists()).toBe(false);
  });

  it('visto em outro endereço: "Sim" troca o endereço do canal; "Não" tira a pergunta', async () => {
    const outro = {
      ...SITE,
      site_last_seen_at: agora(),
      site_last_seen_origin: 'https://loja-teste.com.br',
    };
    const wrapper = montar(outro);
    expect(wrapper.find('[data-outro-endereco]').text()).toContain(
      'O chat apareceu em loja-teste.com.br'
    );
    await wrapper.find('[data-usar-outro-endereco]').trigger('click');
    expect(salvar).toHaveBeenCalledWith({
      id: 51,
      formData: false,
      channel: { website_url: 'https://loja-teste.com.br' },
    });
    await wrapper.find('[data-manter-endereco]').trigger('click');
    expect(wrapper.find('[data-outro-endereco]').exists()).toBe(false);
  });

  it('consulta a cada 10 s com a aba à vista, passa a cada minuto depois de 15 e volta ao voltar para a aba', async () => {
    vi.useFakeTimers();
    const wrapper = montar();
    expect(sinal).toHaveBeenCalledTimes(1);
    expect(sinal).toHaveBeenCalledWith(51);
    vi.advanceTimersByTime(INTERVALO_DO_SINAL * 3);
    expect(sinal).toHaveBeenCalledTimes(4);

    mudarAba('hidden');
    vi.advanceTimersByTime(INTERVALO_DO_SINAL * 3);
    expect(sinal).toHaveBeenCalledTimes(4);

    mudarAba('visible');
    expect(sinal).toHaveBeenCalledTimes(5);
    vi.advanceTimersByTime(JANELA_DO_SINAL);
    const depoisDaJanela = sinal.mock.calls.length;
    // Depois da janela, a tela continua prometendo ficar verde sozinha: uma consulta por minuto.
    vi.advanceTimersByTime(INTERVALO_LENTO_DO_SINAL - 1);
    expect(sinal).toHaveBeenCalledTimes(depoisDaJanela);
    vi.advanceTimersByTime(1);
    expect(sinal).toHaveBeenCalledTimes(depoisDaJanela + 1);

    mudarAba('visible');
    expect(sinal).toHaveBeenCalledTimes(depoisDaJanela + 2);
    vi.advanceTimersByTime(INTERVALO_DO_SINAL);
    expect(sinal).toHaveBeenCalledTimes(depoisDaJanela + 3);
    wrapper.unmount();
    montadas = [];
    vi.advanceTimersByTime(INTERVALO_LENTO_DO_SINAL * 2);
    mudarAba('visible');
    expect(sinal).toHaveBeenCalledTimes(depoisDaJanela + 3);
  });

  it('copiou e não achou onde colar: volta a mandar para alguém, com o WhatsApp na tela', async () => {
    rota.query = { modo: 'eu' };
    const wrapper = montar();
    rota.query = {};
    await wrapper.find('[data-copiar-o-codigo]').trigger('click');
    await flushPromises();
    await wrapper.find('[data-mandar-para-alguem]').trigger('click');
    expect(wrapper.find('[data-mandar-pelo-whatsapp]').exists()).toBe(true);
  });

  it('trocar o endereço sem mudar o site não regrava o endereço guardado', async () => {
    const wrapper = montar();
    await wrapper.find('[data-trocar]').trigger('click');
    await wrapper.find('[data-trocar-endereco]').trigger('submit');
    await flushPromises();
    expect(salvar).not.toHaveBeenCalled();
    expect(wrapper.find('[data-trocar-endereco]').exists()).toBe(false);
  });

  it('trocar o endereço abre com o guardado inteiro: mudar a porta não muda o resto', async () => {
    const wrapper = montar({
      ...SITE,
      website_url: 'http://www.lojaexemplo.com.br:8080',
    });
    await wrapper.find('[data-trocar]').trigger('click');
    const campo = wrapper.find('[data-trocar-endereco] input');
    expect(campo.element.value).toBe('http://www.lojaexemplo.com.br:8080');
    await campo.setValue('http://www.lojaexemplo.com.br:8081');
    await wrapper.find('[data-trocar-endereco]').trigger('submit');
    await flushPromises();
    expect(salvar).toHaveBeenCalledWith(
      expect.objectContaining({
        channel: { website_url: 'http://www.lojaexemplo.com.br:8081' },
      })
    );
  });

  it('com o chat no site, não consulta mais', () => {
    vi.useFakeTimers();
    montar({
      ...SITE,
      site_last_seen_at: agora(),
      site_last_seen_origin: 'https://lojaexemplo.com.br',
    });
    vi.advanceTimersByTime(INTERVALO_DO_SINAL * 5);
    expect(sinal).not.toHaveBeenCalled();
  });

  it('mandou, abriu o site e nada: diz o que conferir, sem acusar, e deixa seguir', async () => {
    vi.useFakeTimers();
    const wrapper = montar();
    await wrapper.find('[data-mandar-pelo-whatsapp]').trigger('click');
    mudarAba('hidden');
    mudarAba('visible');
    vi.advanceTimersByTime(30 * 1000);
    await flushPromises();
    expect(wrapper.find('[data-nao-apareceu]').text()).toContain(
      'Ainda não vimos o chat em lojaexemplo.com.br'
    );
    await wrapper.find('[data-perguntar]').trigger('click');
    expect(abriuNoWhatsapp()).toBe(
      'Já colou o código do chat? Ainda não apareceu em lojaexemplo.com.br.'
    );
    expect(destino(wrapper.find('[data-pode-seguir]')).query).toEqual({
      site: 'visto',
    });
    expect(destino(wrapper.find('[data-continuar]')).query).toEqual({
      site: 'whatsapp',
    });
  });

  it('longe da aba, a espera da conferência não corre', async () => {
    vi.useFakeTimers();
    const wrapper = montar();
    await wrapper.find('[data-mandar-pelo-whatsapp]').trigger('click');
    mudarAba('hidden');
    mudarAba('visible');
    vi.advanceTimersByTime(5 * 1000);
    mudarAba('hidden');
    vi.advanceTimersByTime(60 * 1000);
    mudarAba('visible');
    await flushPromises();
    expect(wrapper.find('[data-nao-apareceu]').exists()).toBe(false);
  });

  it('volta do Pronto: lembra o que ela já fez, e o "mandar de novo" por e-mail abre o e-mail', async () => {
    rota.query = { site: 'whatsapp' };
    const doWhatsapp = montar();
    expect(doWhatsapp.find('[data-mandado]').text()).toContain(
      'Mandado pelo WhatsApp'
    );
    expect(destino(doWhatsapp.find('[data-continuar]')).query).toEqual({
      site: 'whatsapp',
    });
    rota.query = { site: 'email' };
    const doEmail = montar();
    expect(doEmail.find('[data-modo-email]').exists()).toBe(true);
    // Se o e-mail não abrir, o WhatsApp continua ali.
    await doEmail.find('[data-voltar-ao-mandar]').trigger('click');
    expect(doEmail.find('[data-mandar-pelo-whatsapp]').exists()).toBe(true);
    // Sem mandar de novo, o que já tinha feito segue para o Pronto.
    expect(destino(doEmail.find('[data-sem-pressa]')).query).toEqual({
      site: 'email',
    });
  });
});

// #3930 — quando o chat não apareceu, o servidor abre a página e a tela diz o que ele viu, com um passo.
describe('ColocarNoSite: o que o servidor viu no site', () => {
  const responder = estado => ({ data: { estado } });
  const APARECEU = {
    ...SITE,
    site_last_seen_at: agora(),
    site_last_seen_origin: 'https://lojaexemplo.com.br',
  };
  const voltarEEsperar = async () => {
    mudarAba('hidden');
    mudarAba('visible');
    await flushPromises();
    vi.advanceTimersByTime(30 * 1000);
    await flushPromises();
  };
  // Mandou pelo WhatsApp, voltou para a aba e meio minuto depois o chat não apareceu.
  const ateNaoAparecer = async () => {
    vi.useFakeTimers();
    const wrapper = montar();
    await wrapper.find('[data-mandar-pelo-whatsapp]').trigger('click');
    await voltarEEsperar();
    return wrapper;
  };
  const diagnostico = wrapper => wrapper.find('[data-diagnostico]');
  const passo = wrapper => wrapper.find('[data-passo-do-diagnostico]');
  const link = wrapper => wrapper.find('[data-link-do-diagnostico]');
  const topo = wrapper => wrapper.find('[data-apoio-do-site]').text();

  it('não confere nada antes de a pessoa mandar o código', async () => {
    vi.useFakeTimers();
    montar();
    await voltarEEsperar();
    expect(pedir).not.toHaveBeenCalled();
  });

  it('espera o servidor e diz que o código está lá: falta abrir o site', async () => {
    pedir.mockResolvedValue(responder('conferindo'));
    consultar
      .mockResolvedValueOnce(responder('conferindo'))
      .mockResolvedValue(responder('codigo_na_pagina'));
    const wrapper = await ateNaoAparecer();
    expect(pedir).toHaveBeenCalledWith(51);
    expect(diagnostico(wrapper).text()).toContain(
      'Procurando o código em lojaexemplo.com.br'
    );
    expect(passo(wrapper).exists()).toBe(false);
    expect(wrapper.find('[data-continuar]').exists()).toBe(true);

    vi.advanceTimersByTime(INTERVALO_DA_CONFERENCIA);
    await flushPromises();
    vi.advanceTimersByTime(INTERVALO_DA_CONFERENCIA);
    await flushPromises();
    expect(diagnostico(wrapper).text()).toContain(
      'O código já está em lojaexemplo.com.br'
    );
    expect(wrapper.find('[data-nao-apareceu]').exists()).toBe(false);
    // O topo não desmente o aviso.
    expect(topo(wrapper)).toBe(
      'O código já está em lojaexemplo.com.br. Falta o chat aparecer.'
    );
    await passo(wrapper).trigger('click');
    expect(window.open).toHaveBeenLastCalledWith(
      'https://lojaexemplo.com.br',
      '_blank',
      'noopener,noreferrer'
    );
    // Com o resultado na tela, nada mais é consultado.
    vi.advanceTimersByTime(PRAZO_DA_CONFERENCIA - 1);
    expect(consultar).toHaveBeenCalledTimes(2);
  });

  it('código na página pela segunda vez: em vez de repetir, oferece ajuda e deixa seguir', async () => {
    pedir.mockResolvedValue(responder('codigo_na_pagina'));
    vi.useFakeTimers();
    rota.query = { modo: 'eu' };
    const wrapper = montar();
    await wrapper.find('[data-copiar-o-codigo]').trigger('click');
    await flushPromises();
    await voltarEEsperar();
    expect(wrapper.find('[data-pedir-ajuda]').exists()).toBe(false);
    expect(wrapper.find('[data-mandar-para-alguem]').exists()).toBe(false);
    // Já colou: os passos de colar saem, e a espera diz só o que falta.
    expect(wrapper.find('[data-tres-passos]').exists()).toBe(false);
    expect(wrapper.find('[data-copiar-o-codigo]').exists()).toBe(false);
    mudarAba('hidden');
    mudarAba('visible');
    await flushPromises();
    expect(wrapper.find('[data-espera]').text()).toContain(
      'Esperando o chat aparecer em lojaexemplo.com.br'
    );
    await voltarEEsperar();
    expect(diagnostico(wrapper).text()).toContain('peça ajuda ao nosso');
    expect(wrapper.text()).toContain('O chat ainda não apareceu');
    expect(wrapper.find('[data-pedir-ajuda]').exists()).toBe(true);
    expect(destino(wrapper.find('[data-pode-seguir]')).query).toEqual({
      site: 'visto',
    });
  });

  it('enquanto espera de novo, o que já se sabe do site continua valendo', async () => {
    pedir.mockResolvedValueOnce(responder('codigo_de_outro_canal'));
    const wrapper = await ateNaoAparecer();
    const sabido = topo(wrapper);
    mudarAba('hidden');
    mudarAba('visible');
    await flushPromises();
    expect(diagnostico(wrapper).exists()).toBe(false);
    expect(topo(wrapper)).toBe(sabido);

    pedir.mockResolvedValue(responder('limite'));
    vi.advanceTimersByTime(30 * 1000);
    await flushPromises();
    expect(wrapper.find('[data-nao-apareceu]').exists()).toBe(true);
    expect(wrapper.find('[data-pode-seguir]').exists()).toBe(false);
  });

  it('código de outro canal: manda o certo, com a mensagem que pede para tirar o de lá', async () => {
    pedir.mockResolvedValue(responder('codigo_de_outro_canal'));
    const wrapper = await ateNaoAparecer();
    expect(diagnostico(wrapper).text()).toContain(
      'lojaexemplo.com.br está com o código de outro chat'
    );
    expect(passo(wrapper).text()).toBe('Mandar o código certo');
    // O botão que ela vê no site é o do outro chat.
    expect(wrapper.find('[data-pode-seguir]').exists()).toBe(false);
    await passo(wrapper).trigger('click');
    expect(abriuNoWhatsapp()).toContain('Apague esse código inteiro');
    expect(abriuNoWhatsapp()).toContain(CODIGO);
  });

  it('o endereço mudou em outra aba: o que se viu no antigo não vale para o novo', async () => {
    pedir.mockResolvedValue(responder('codigo_de_outro_canal'));
    const wrapper = await ateNaoAparecer();
    await wrapper.setProps({
      inbox: { ...SITE, website_url: 'https://lojanova.com.br' },
    });
    expect(diagnostico(wrapper).exists()).toBe(false);
    await wrapper.find('[data-perguntar]').trigger('click');
    expect(abriuNoWhatsapp()).toContain('lojanova.com.br');
  });

  it('código de outro canal, para quem coloca sozinho: copia o certo', async () => {
    vi.useFakeTimers();
    pedir.mockResolvedValue(responder('codigo_de_outro_canal'));
    rota.query = { modo: 'eu' };
    const wrapper = montar();
    await wrapper.find('[data-copiar-o-codigo]').trigger('click');
    await flushPromises();
    await voltarEEsperar();
    expect(passo(wrapper).text()).toBe('Copiar de novo');
    await passo(wrapper).trigger('click');
    await flushPromises();
    expect(copiar).toHaveBeenLastCalledWith(CODIGO);
    expect(passo(wrapper).text()).toBe('Código copiado');
  });

  it('não achou: não diz que falta, pergunta a quem cuida do site ou abre o site', async () => {
    pedir.mockResolvedValue(responder('nao_achamos'));
    const wrapper = await ateNaoAparecer();
    const texto = diagnostico(wrapper).text();
    expect(texto).toContain('Não achamos o código em lojaexemplo.com.br');
    expect(texto).toContain('às vezes só assim o chat aparece para nós');
    await passo(wrapper).trigger('click');
    expect(abriuNoWhatsapp()).toBe(
      'Já colou o código do chat? Ainda não apareceu em lojaexemplo.com.br.'
    );
  });

  it('não achou, para quem mandou por e-mail: a pergunta vai por e-mail', async () => {
    vi.useFakeTimers();
    pedir.mockResolvedValue(responder('nao_achamos'));
    const wrapper = montar();
    await wrapper.find('[data-mandar-por-email]').trigger('click');
    await wrapper
      .find('[data-email-de-quem] input')
      .setValue('site@lojaexemplo.com.br');
    await wrapper.find('[data-modo-email]').trigger('submit');
    await voltarEEsperar();
    await passo(wrapper).trigger('click');
    expect(abrirEmail.mock.calls.at(-1)[0]).toContain(
      'mailto:site@lojaexemplo.com.br?subject='
    );
    expect(window.open).not.toHaveBeenCalled();
    await link(wrapper).trigger('click');
    expect(window.open).toHaveBeenCalledTimes(1);
  });

  it('não abriu o site e o endereço está certo: salvar sem mudar confere de novo', async () => {
    pedir.mockResolvedValue(responder('nao_abriu'));
    const wrapper = await ateNaoAparecer();
    await link(wrapper).trigger('click');
    await wrapper.find('[data-trocar-endereco]').trigger('submit');
    await flushPromises();
    expect(salvar).not.toHaveBeenCalled();
    expect(pedir).toHaveBeenCalledTimes(2);
    expect(diagnostico(wrapper).exists()).toBe(true);
  });

  it('não abriu o site: leva ao endereço, e o novo também é conferido', async () => {
    pedir.mockResolvedValue(responder('nao_abriu'));
    const wrapper = await ateNaoAparecer();
    expect(diagnostico(wrapper).text()).toContain(
      'Não conseguimos abrir lojaexemplo.com.br'
    );
    expect(wrapper.find('[data-continuar]').exists()).toBe(true);
    await link(wrapper).trigger('click');
    await wrapper
      .find('[data-trocar-endereco] input')
      .setValue('lojanova.com.br');
    await wrapper.find('[data-trocar-endereco]').trigger('submit');
    await flushPromises();
    expect(diagnostico(wrapper).exists()).toBe(false);
    vi.advanceTimersByTime(30 * 1000);
    await flushPromises();
    expect(pedir).toHaveBeenCalledTimes(2);
  });

  it('demorou demais: para de procurar e fica com o texto de sempre', async () => {
    pedir.mockResolvedValue(responder('conferindo'));
    consultar.mockResolvedValue(responder('conferindo'));
    const wrapper = await ateNaoAparecer();
    expect(diagnostico(wrapper).exists()).toBe(true);
    vi.advanceTimersByTime(PRAZO_DA_CONFERENCIA);
    await flushPromises();
    expect(diagnostico(wrapper).exists()).toBe(false);
    expect(wrapper.find('[data-nao-apareceu]').text()).toContain(
      'Ainda não vimos o chat em lojaexemplo.com.br'
    );
    const consultas = consultar.mock.calls.length;
    vi.advanceTimersByTime(PRAZO_DA_CONFERENCIA);
    await flushPromises();
    expect(consultar).toHaveBeenCalledTimes(consultas);
  });

  it.each([
    ['o servidor falhou', () => Promise.reject(new Error('500'))],
    ['passou do limite', () => Promise.reject(new Error('429'))],
    ['o pedido venceu', () => Promise.resolve(responder('sem_conferencia'))],
    ['a resposta é desconhecida', () => Promise.resolve(responder('outra'))],
  ])('%s: fica com o texto de sempre, sem erro', async (_caso, resposta) => {
    pedir.mockImplementation(resposta);
    const wrapper = await ateNaoAparecer();
    expect(diagnostico(wrapper).exists()).toBe(false);
    expect(wrapper.find('[data-nao-apareceu]').exists()).toBe(true);
    expect(wrapper.find('[data-perguntar]').exists()).toBe(true);
  });

  it('o chat apareceu no navegador: fica verde, e a resposta atrasada do servidor não muda nada', async () => {
    let chegar;
    pedir.mockReturnValue(
      new Promise(resolve => {
        chegar = resolve;
      })
    );
    const wrapper = await ateNaoAparecer();
    await wrapper.setProps({ inbox: APARECEU });
    chegar(responder('nao_achamos'));
    await flushPromises();
    expect(wrapper.find('[data-apareceu]').exists()).toBe(true);
    expect(diagnostico(wrapper).exists()).toBe(false);
  });

  it('o chat apareceu em outro endereço: a pergunta vale mais que o diagnóstico', async () => {
    pedir.mockResolvedValue(responder('nao_achamos'));
    const wrapper = await ateNaoAparecer();
    expect(diagnostico(wrapper).exists()).toBe(true);
    await wrapper.setProps({
      inbox: {
        ...APARECEU,
        site_last_seen_origin: 'https://loja-teste.com.br',
      },
    });
    expect(wrapper.find('[data-outro-endereco]').exists()).toBe(true);
    expect(diagnostico(wrapper).exists()).toBe(false);
  });
});

describe('ColocarNoSite: trocar o endereço', () => {
  it('confere como na parte 1 e salva o endereço lido', async () => {
    const wrapper = montar();
    await wrapper.find('[data-trocar]').trigger('click');
    const campo = wrapper.find('[data-trocar-endereco] input');
    await campo.setValue('loja@gmail.com');
    await wrapper.find('[data-trocar-endereco]').trigger('submit');
    expect(salvar).not.toHaveBeenCalled();
    expect(wrapper.find('[data-trocar-endereco] [role="alert"]').text()).toBe(
      'Isso é um e-mail. Escreva o endereço do site, por exemplo lojaexemplo.com.br.'
    );
    await campo.setValue('www.lojanova.com.br/');
    await wrapper.find('[data-trocar-endereco]').trigger('submit');
    await flushPromises();
    expect(salvar).toHaveBeenCalledWith({
      id: 51,
      formData: false,
      channel: { website_url: 'https://www.lojanova.com.br' },
    });
    expect(wrapper.find('[data-trocar-endereco]').exists()).toBe(false);
  });
});
