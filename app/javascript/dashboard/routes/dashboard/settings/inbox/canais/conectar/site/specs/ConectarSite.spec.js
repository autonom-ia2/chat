import { reactive } from 'vue';
import { mount, flushPromises } from '@vue/test-utils';
import ConectarSite from '../ConectarSite.vue';
import ConectarSitePorta from '../ConectarSitePorta.vue';
import { criarLoja, global, destino } from '../../specs/apoio';

// #3910 — Conectar, parte 1 do chat do site: só o endereço. O canal nasce no "Continuar para o código", com o nome da
// empresa; o que não deixa seguir fica na tela, com o caminho. Flag desligada: o formulário de sempre.

vi.mock('vue-i18n', async () => {
  const { traduzir } = await import('../../specs/apoio');
  return { useI18n: () => ({ t: traduzir, locale: { value: 'pt_BR' } }) };
});

const { rota, push, replace } = vi.hoisted(() => ({
  rota: {
    name: 'settings_inboxes_page_channel',
    params: { accountId: '7', sub_page: 'website' },
    query: {},
  },
  push: vi.fn(),
  replace: vi.fn(),
}));
vi.mock('vue-router', () => ({
  useRoute: () => rota,
  useRouter: () => ({ push, replace }),
}));
// O formulário de sempre importa o roteador inteiro: no teste, basta saber que é ele.
vi.mock('../../../../channels/Website.vue', () => ({
  default: { template: '<div data-formulario-antigo />' },
}));

// A lista conferida depois de uma falha vem direto do servidor, sem a cópia guardada no navegador.
const { buscarCanais } = vi.hoisted(() => ({ buscarCanais: vi.fn() }));
vi.mock('dashboard/api/inboxes', () => ({ default: { get: buscarCanais } }));
const criarCanal = vi.fn();
// Reativo: buscar a lista de novo (depois de uma falha) muda os canais que a tela vê.
const estado = reactive({});
const montar = (componente = ConectarSite) =>
  mount(componente, {
    attachTo: document.body,
    global: global(
      criarLoja(estado, {
        'inboxes/createWebsiteChannel': (_contexto, dados) => criarCanal(dados),
      })
    ),
  });

const escrever = (wrapper, texto) =>
  wrapper.find('[data-endereco-do-site] input').setValue(texto);
const continuar = async wrapper => {
  await wrapper.find('form').trigger('submit');
  await flushPromises();
};
const SITE = {
  id: 51,
  name: 'Loja',
  channel_type: 'Channel::WebWidget',
  website_url: 'https://www.lojaexemplo.com.br',
};

beforeEach(() => {
  Object.assign(estado, { flagSite: true, caixas: [] });
  criarCanal.mockReset().mockResolvedValue({ id: 88 });
  buscarCanais.mockReset().mockResolvedValue({ data: { payload: [] } });
  push.mockReset();
  replace.mockReset();
});

describe('ConectarSitePorta', () => {
  it('com a flag, a jornada nova; sem ela, o formulário de sempre', async () => {
    const nova = montar(ConectarSitePorta);
    expect(nova.find('[data-conectar-site]').exists()).toBe(true);
    estado.flagSite = false;
    const antiga = montar(ConectarSitePorta);
    expect(antiga.find('[data-formulario-antigo]').exists()).toBe(true);
    expect(antiga.find('[data-conectar-site]').exists()).toBe(false);
  });
});

describe('ConectarSite', () => {
  it('cria o chat com o nome da empresa e segue para o código', async () => {
    const wrapper = montar();
    expect(wrapper.find('[data-linha-do-nome]').text()).toContain('Loja');
    await escrever(wrapper, 'www.LojaExemplo.com.br/contato');
    await continuar(wrapper);
    expect(criarCanal).toHaveBeenCalledWith({
      name: 'Loja',
      channel: {
        type: 'web_widget',
        website_url: 'https://www.lojaexemplo.com.br',
      },
    });
    expect(replace).toHaveBeenCalledWith({
      name: 'settings_inboxes_conectar',
      params: { accountId: '7', inbox_id: 88 },
    });
  });

  it('com "Mudar", vale o nome escrito; vazio, pede o nome', async () => {
    const wrapper = montar();
    await wrapper.find('[data-mudar-nome]').trigger('click');
    const campo = wrapper.find('[data-nome-do-chat] input');
    expect(campo.element.value).toBe('Loja');
    await campo.setValue('  ');
    await escrever(wrapper, 'lojaexemplo.com.br');
    await continuar(wrapper);
    expect(criarCanal).not.toHaveBeenCalled();
    expect(wrapper.find('[data-nome-do-chat]').text()).toContain(
      'Escreva o nome'
    );
    await campo.setValue('Loja Exemplo');
    await continuar(wrapper);
    expect(criarCanal.mock.calls[0][0].name).toBe('Loja Exemplo');
  });

  it('sem endereço, diz o que escrever e não cria', async () => {
    const wrapper = montar();
    await continuar(wrapper);
    const ajuda = wrapper.find('[data-ajuda-do-endereco]');
    expect(ajuda.attributes('role')).toBe('alert');
    expect(ajuda.text()).toContain('Escreva o endereço do seu site');
    expect(criarCanal).not.toHaveBeenCalled();
  });

  it('no e-mail de uma empresa, oferece o domínio e cria com ele', async () => {
    const wrapper = montar();
    await escrever(wrapper, 'contato@lojaexemplo.com.br');
    await continuar(wrapper);
    expect(criarCanal).not.toHaveBeenCalled();
    expect(wrapper.find('[data-ajuda-do-endereco]').text()).toContain(
      'O seu site é lojaexemplo.com.br?'
    );
    // A oferta vira o botão principal: o Continuar sai, para não haver um botão que não faz nada.
    expect(wrapper.find('[data-continuar]').exists()).toBe(false);
    await wrapper.find('[data-usar-oferta]').trigger('click');
    await flushPromises();
    expect(criarCanal.mock.calls[0][0].channel.website_url).toBe(
      'https://lojaexemplo.com.br'
    );
  });

  it('com a oferta na tela, o Enter aceita a oferta', async () => {
    const wrapper = montar();
    await escrever(wrapper, 'contato@lojaexemplo.com.br');
    await continuar(wrapper);
    expect(criarCanal).not.toHaveBeenCalled();
    await continuar(wrapper);
    expect(criarCanal.mock.calls[0][0].channel.website_url).toBe(
      'https://lojaexemplo.com.br'
    );
  });

  it('no e-mail gratuito, só pede o endereço do site', async () => {
    const wrapper = montar();
    await escrever(wrapper, 'loja@gmail.com');
    await continuar(wrapper);
    expect(wrapper.find('[data-usar-oferta]').exists()).toBe(false);
    expect(wrapper.find('[data-ajuda-do-endereco]').text()).toContain(
      'Escreva o endereço do site'
    );
  });

  it('o mesmo site, ainda sem visita: continua de onde parou, sem criar outro', async () => {
    estado.caixas = [SITE];
    const wrapper = montar();
    await escrever(wrapper, 'lojaexemplo.com.br');
    await continuar(wrapper);
    expect(criarCanal).not.toHaveBeenCalled();
    const jaTem = wrapper.find('[data-ja-tem]');
    expect(jaTem.text()).toContain(
      'Você já começou a colocar o chat em lojaexemplo.com.br'
    );
    await wrapper.find('[data-continuar-existente]').trigger('click');
    expect(push).toHaveBeenCalledWith({
      name: 'settings_inboxes_conectar',
      params: { accountId: '7', inbox_id: 51 },
    });
  });

  it('o mesmo site, visto há dias ou em outro domínio: continua a instalar, sem dizer que funciona', async () => {
    const diasAtras = Math.floor(Date.now() / 1000) - 9 * 24 * 60 * 60;
    estado.caixas = [
      {
        ...SITE,
        site_last_seen_at: diasAtras,
        site_last_seen_origin: 'https://www.lojaexemplo.com.br',
      },
    ];
    const wrapper = montar();
    await escrever(wrapper, 'lojaexemplo.com.br');
    await continuar(wrapper);
    expect(wrapper.find('[data-ja-tem]').text()).not.toContain(
      'já tem um chat funcionando'
    );
  });

  it('o mesmo site, já visto: abre o chat que existe', async () => {
    estado.caixas = [
      {
        ...SITE,
        site_last_seen_at: Math.floor(Date.now() / 1000),
        site_last_seen_origin: 'https://www.lojaexemplo.com.br',
      },
    ];
    const wrapper = montar();
    await escrever(wrapper, 'https://lojaexemplo.com.br');
    await continuar(wrapper);
    expect(wrapper.find('[data-ja-tem]').text()).toContain(
      'já tem um chat funcionando'
    );
    await wrapper.find('[data-continuar-existente]').trigger('click');
    expect(push).toHaveBeenCalledWith({
      name: 'settings_inbox_show',
      params: { accountId: '7', inboxId: 51 },
    });
    await wrapper.find('[data-usar-outro]').trigger('click');
    expect(wrapper.find('[data-conectar-site]').exists()).toBe(true);
  });

  // A primeira falha o sistema tenta de novo sozinho, depois de 2 s; o aviso só aparece se falhar outra vez.
  const continuarComEspera = async wrapper => {
    await wrapper.find('form').trigger('submit');
    await flushPromises();
    await vi.advanceTimersByTimeAsync(2000);
    await flushPromises();
  };

  it('a internet piscou: tenta de novo sozinho e segue, sem aviso', async () => {
    vi.useFakeTimers({ toFake: ['setTimeout'] });
    criarCanal
      .mockRejectedValueOnce(new Error('rede'))
      .mockResolvedValueOnce({ id: 88 });
    const wrapper = montar();
    await escrever(wrapper, 'lojaexemplo.com.br');
    await continuarComEspera(wrapper);
    expect(criarCanal).toHaveBeenCalledTimes(2);
    expect(wrapper.find('[data-nao-criou]').exists()).toBe(false);
    expect(replace).toHaveBeenCalled();
    vi.useRealTimers();
  });

  it('a resposta se perdeu com o chat já criado: acha na lista e não cria outro', async () => {
    vi.useFakeTimers({ toFake: ['setTimeout'] });
    criarCanal.mockRejectedValueOnce(new Error('rede'));
    buscarCanais.mockResolvedValue({
      data: { payload: [{ ...SITE, id: 77 }] },
    });
    const wrapper = montar();
    await escrever(wrapper, 'lojaexemplo.com.br');
    await continuarComEspera(wrapper);
    expect(criarCanal).toHaveBeenCalledTimes(1);
    expect(replace.mock.calls[0][0].params.inbox_id).toBe(77);
    vi.useRealTimers();
  });

  it('sem conseguir buscar a lista de novo, não cria outro às cegas: mostra o aviso', async () => {
    vi.useFakeTimers({ toFake: ['setTimeout'] });
    criarCanal.mockRejectedValueOnce(new Error('rede'));
    buscarCanais.mockRejectedValue(new Error('rede'));
    const wrapper = montar();
    await escrever(wrapper, 'lojaexemplo.com.br');
    await continuarComEspera(wrapper);
    expect(criarCanal).toHaveBeenCalledTimes(1);
    expect(wrapper.find('[data-nao-criou]').exists()).toBe(true);
    vi.useRealTimers();
  });

  it('quem sai da tela durante a nova tentativa não cria nada por ela, mas o chat é conferido', async () => {
    vi.useFakeTimers({ toFake: ['setTimeout'] });
    criarCanal.mockRejectedValueOnce(new Error('rede'));
    const wrapper = montar();
    await escrever(wrapper, 'lojaexemplo.com.br');
    await wrapper.find('form').trigger('submit');
    await flushPromises();
    rota.fullPath = '/outra-tela';
    await vi.advanceTimersByTimeAsync(2000);
    await flushPromises();
    expect(criarCanal).toHaveBeenCalledTimes(1);
    expect(buscarCanais).toHaveBeenCalledTimes(1);
    expect(replace).not.toHaveBeenCalled();
    delete rota.fullPath;
    vi.useRealTimers();
  });

  it('não criou: primeiro só "Tentar de novo"; na segunda, o pedido de ajuda', async () => {
    vi.useFakeTimers({ toFake: ['setTimeout'] });
    criarCanal.mockRejectedValue(new Error('rede'));
    const wrapper = montar();
    await escrever(wrapper, 'lojaexemplo.com.br');
    await continuarComEspera(wrapper);
    expect(criarCanal).toHaveBeenCalledTimes(2);
    expect(wrapper.find('[data-nao-criou]').exists()).toBe(true);
    expect(wrapper.find('[data-continuar]').exists()).toBe(false);
    expect(wrapper.find('[data-pedir-ajuda-a-equipe]').exists()).toBe(false);
    expect(wrapper.find('[data-endereco-do-site] input').element.value).toBe(
      'lojaexemplo.com.br'
    );
    await wrapper.find('[data-tentar-de-novo]').trigger('click');
    await flushPromises();
    await vi.advanceTimersByTimeAsync(2000);
    await flushPromises();
    expect(wrapper.find('[data-pedir-ajuda-a-equipe]').exists()).toBe(true);
    criarCanal.mockResolvedValue({ id: 88 });
    await wrapper.find('[data-tentar-de-novo]').trigger('click');
    await flushPromises();
    expect(replace).toHaveBeenCalled();
    vi.useRealTimers();
  });

  it('sem site e sem WhatsApp: leva a conectar o WhatsApp', async () => {
    const wrapper = montar();
    await wrapper.find('[data-ainda-nao-tenho-site]').trigger('click');
    expect(wrapper.find('[data-sem-site]').text()).toContain(
      'Comece pelo WhatsApp'
    );
    expect(destino(wrapper.find('[data-conectar-whatsapp]'))).toEqual({
      name: 'settings_inbox_new',
      params: { accountId: '7' },
    });
    await wrapper.find('[data-tenho-site]').trigger('click');
    expect(wrapper.find('[data-conectar-site]').exists()).toBe(true);
  });

  it('sem site, com WhatsApp: volta para os canais', async () => {
    estado.caixas = [{ id: 3, channel_type: 'Channel::Whatsapp' }];
    const wrapper = montar();
    await wrapper.find('[data-ainda-nao-tenho-site]').trigger('click');
    expect(wrapper.find('[data-sem-site]').text()).toContain(
      'já falam com vocês pelo WhatsApp'
    );
    expect(destino(wrapper.find('[data-voltar-aos-canais]'))).toEqual({
      name: 'settings_inbox_list',
      params: { accountId: '7' },
    });
  });
});
