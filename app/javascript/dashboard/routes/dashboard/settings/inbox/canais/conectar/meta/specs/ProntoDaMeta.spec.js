import { mount, flushPromises, enableAutoUnmount } from '@vue/test-utils';
import ConversationAPI from 'dashboard/api/inbox/conversation';
import ProntoDaMeta from '../ProntoDaMeta.vue';
import { INSTAGRAM, PAGINA, criarLoja, destino, global } from './apoio';

// #3911 — o Pronto do Instagram: o perfil, quem atende, um botão principal, o teste pelo Direct e o caminho no
// aplicativo quando o "oi" não chega.

vi.mock('vue-i18n', async () => {
  const apoio = await import('./apoio');
  return {
    useI18n: () => ({ t: apoio.traduzir, locale: { value: 'pt_BR' } }),
    I18nT: apoio.I18nT,
  };
});

const { rota } = vi.hoisted(() => ({
  rota: {
    name: 'settings_inboxes_pronto',
    params: { accountId: '7', inbox_id: '61' },
    query: {},
  },
}));
vi.mock('vue-router', () => ({
  useRoute: () => rota,
  useRouter: () => ({ push: vi.fn(), replace: vi.fn() }),
}));

vi.mock('dashboard/api/inbox/conversation', () => ({
  default: { meta: vi.fn() },
}));
const conversas = quantas =>
  ConversationAPI.meta.mockResolvedValue({
    data: { meta: { all_count: quantas } },
  });

// Cada tela escuta a troca de aba: a do teste anterior responderia ao evento do seguinte.
enableAutoUnmount(afterEach);

const estado = {};
const montar = async props => {
  const wrapper = mount(ProntoDaMeta, {
    props: { caixa: INSTAGRAM, ...props },
    global: global(criarLoja(estado), { MolduraDaJornada: false }),
  });
  await flushPromises();
  return wrapper;
};

describe('ProntoDaMeta', () => {
  beforeEach(() => {
    vi.useFakeTimers();
    estado.papel = 'administrator';
    estado.caixas = [];
    estado.flags = [];
    window.chatwootConfig = { instagramAppId: 'app' };
    ConversationAPI.meta.mockReset();
    conversas(0);
  });
  afterEach(() => {
    vi.useRealTimers();
  });

  it('quem veio do agente volta a ele pelo botão principal', async () => {
    const volta = { rotulo: 'Voltar para Clara', rota: { name: 'agente' } };
    const wrapper = await montar({ volta });
    const botao = wrapper.get('[data-voltar-ao-agente]');
    expect(botao.text()).toBe('Voltar para Clara');
    expect(destino(botao)).toEqual(volta.rota);
    expect(wrapper.find('[data-ver-conversas]').exists()).toBe(true);
    expect(wrapper.find('[data-outro-canal]').exists()).toBe(false);
  });

  it('mostra o perfil, quem atende e leva às conversas do canal', async () => {
    const wrapper = await montar({ quemAtende: 'Ana Souza e Bruno Lima' });
    expect(wrapper.find('h1').text()).toBe(
      'Pronto. Seu Instagram já atende por aqui'
    );
    const resumo = wrapper.find('[data-resumo]').text();
    expect(resumo).toContain('@lojaexemplo');
    // O canal leva o nome do perfil: o resumo não repete.
    expect(wrapper.find('[data-canal]').exists()).toBe(false);
    expect(wrapper.find('[data-esperando]').text()).toContain(
      'avisa sozinha quando o “oi” chegar'
    );
    expect(wrapper.find('[data-quem]').text()).toContain(
      'Ana Souza e Bruno Lima'
    );
    expect(destino(wrapper.find('[data-ver-conversas]'))).toEqual({
      name: 'inbox_dashboard',
      params: { accountId: '7', inbox_id: 61 },
    });
    expect(wrapper.find('[data-conferir]').text()).toContain(
      'mandar um “oi” no Direct do @lojaexemplo'
    );
  });

  it('o "oi" que não chega abre o caminho no aplicativo e o suporte', async () => {
    const wrapper = await montar({ quemAtende: 'Ana Souza' });
    expect(wrapper.text()).not.toContain('Ferramentas conectadas');
    await wrapper.find('[data-nao-chegou]').trigger('click');
    const texto = wrapper.text();
    expect(texto).toContain('Mensagens e respostas aos stories');
    expect(texto).toContain('Ferramentas conectadas');
    expect(texto).toContain('Permitir acesso às mensagens');
    expect(wrapper.find('[data-pedir-ajuda]').attributes('data-motivo')).toBe(
      'TESTE'
    );
  });

  it('o canal com outro nome aparece no resumo', async () => {
    const wrapper = await montar({
      caixa: { ...INSTAGRAM, name: 'Instagram Loja Exemplo' },
    });
    expect(wrapper.find('[data-canal]').text()).toContain(
      'Instagram Loja Exemplo'
    );
  });

  it('o primeiro "oi" chega: a tela fica verde sozinha e para de olhar', async () => {
    const wrapper = await montar({ quemAtende: 'Ana Souza' });
    expect(wrapper.find('[data-chegou]').exists()).toBe(false);
    conversas(1);
    await vi.advanceTimersByTimeAsync(10000);
    await flushPromises();
    expect(wrapper.find('[data-chegou]').text()).toContain(
      'Chegou a primeira mensagem do Direct'
    );
    expect(wrapper.find('[data-nao-chegou]').exists()).toBe(false);
    const chamadas = ConversationAPI.meta.mock.calls.length;
    await vi.advanceTimersByTimeAsync(20000);
    expect(ConversationAPI.meta.mock.calls.length).toBe(chamadas);
  });

  it('nada chegou em 3 minutos: abre sozinho o caminho no aplicativo', async () => {
    const wrapper = await montar({ quemAtende: 'Ana Souza' });
    expect(wrapper.text()).not.toContain('Ferramentas conectadas');
    await vi.advanceTimersByTimeAsync(3 * 60 * 1000 + 15000);
    await flushPromises();
    expect(wrapper.text()).toContain('Ferramentas conectadas');
    expect(wrapper.find('[data-chegou]').exists()).toBe(false);
  });

  it('voltar à aba minutos depois com o "oi" recebido: fica verde, sem abrir o "não chegou" no meio', async () => {
    const wrapper = await montar({ quemAtende: 'Ana Souza' });
    vi.setSystemTime(Date.now() + 5 * 60 * 1000);
    let responder;
    ConversationAPI.meta.mockReturnValueOnce(
      new Promise(resolve => {
        responder = resolve;
      })
    );
    document.dispatchEvent(new Event('visibilitychange'));
    await flushPromises();
    expect(wrapper.text()).not.toContain('Ferramentas conectadas');
    responder({ data: { meta: { all_count: 1 } } });
    await flushPromises();
    expect(wrapper.find('[data-chegou]').exists()).toBe(true);
  });

  it('quem abriu e fechou o "não chegou" à mão não vê a tela abrir sozinha', async () => {
    const wrapper = await montar({ quemAtende: 'Ana Souza' });
    await wrapper.find('[data-nao-chegou]').trigger('click');
    await wrapper.find('[data-nao-chegou]').trigger('click');
    await vi.advanceTimersByTimeAsync(4 * 60 * 1000);
    expect(wrapper.text()).not.toContain('Ferramentas conectadas');
  });

  it('quem fecha o "não chegou" não vê a tela abrir de novo sozinha', async () => {
    const wrapper = await montar({ quemAtende: 'Ana Souza' });
    await vi.advanceTimersByTimeAsync(3 * 60 * 1000 + 15000);
    await wrapper.find('[data-nao-chegou]').trigger('click');
    await vi.advanceTimersByTimeAsync(30000);
    expect(wrapper.text()).not.toContain('Ferramentas conectadas');
  });

  it('depois de 15 min olha a cada minuto, e o "oi" atrasado ainda avisa', async () => {
    const wrapper = await montar({ quemAtende: 'Ana Souza' });
    await vi.advanceTimersByTimeAsync(16 * 60 * 1000);
    const depoisDaJanela = ConversationAPI.meta.mock.calls.length;
    await vi.advanceTimersByTimeAsync(60 * 1000);
    expect(ConversationAPI.meta.mock.calls.length).toBe(depoisDaJanela + 1);

    // Voltar para a aba olha na hora e retoma os 10 s.
    document.dispatchEvent(new Event('visibilitychange'));
    await flushPromises();
    expect(ConversationAPI.meta.mock.calls.length).toBe(depoisDaJanela + 2);
    await vi.advanceTimersByTimeAsync(10000);
    expect(ConversationAPI.meta.mock.calls.length).toBe(depoisDaJanela + 3);

    await vi.advanceTimersByTimeAsync(20 * 60 * 1000);
    conversas(1);
    await vi.advanceTimersByTimeAsync(60 * 1000);
    expect(wrapper.find('[data-chegou]').exists()).toBe(true);
  });

  it('sai da tela e para de olhar', async () => {
    const wrapper = await montar({ quemAtende: 'Ana Souza' });
    const antes = ConversationAPI.meta.mock.calls.length;
    wrapper.unmount();
    await vi.advanceTimersByTimeAsync(60 * 1000);
    expect(ConversationAPI.meta.mock.calls.length).toBe(antes);
  });

  it('voltar à aba antes da primeira resposta: o "oi" que chega depois ainda conta', async () => {
    let responder;
    ConversationAPI.meta.mockReset();
    ConversationAPI.meta.mockReturnValueOnce(
      new Promise(resolve => {
        responder = resolve;
      })
    );
    const wrapper = await montar({ quemAtende: 'Ana Souza' });
    conversas(1);
    document.dispatchEvent(new Event('visibilitychange'));
    await flushPromises();
    responder({ data: { meta: { all_count: 0 } } });
    await flushPromises();
    await vi.advanceTimersByTimeAsync(10000);
    expect(wrapper.find('[data-chegou]').exists()).toBe(true);
  });

  it('quem não vê todas as conversas: sem o "avisa sozinha", que ficaria em zero', async () => {
    estado.papel = 'agent';
    const wrapper = await montar({ quemAtende: 'Ana Souza' });
    expect(wrapper.find('[data-esperando]').exists()).toBe(false);
    await vi.advanceTimersByTimeAsync(4 * 60 * 1000);
    expect(ConversationAPI.meta).not.toHaveBeenCalled();
    expect(wrapper.text()).not.toContain('Ferramentas conectadas');
  });

  it('sem ninguém para atender, leva de volta a Quem atende', async () => {
    const wrapper = await montar({ semEquipe: true });
    // Só afirma a conexão: sem equipe, esta tela não confere se o Direct está chegando.
    expect(wrapper.text()).toContain('O Instagram já está conectado.');
    expect(wrapper.text()).not.toContain('já chegam');
    // Nem promete avisar: sem equipe, ninguém está olhando por ela.
    await wrapper.find('[data-nao-chegou]').trigger('click');
    expect(wrapper.text()).toContain('olhe em Conversas');
    expect(wrapper.text()).not.toContain('esta tela avisa');
    expect(wrapper.find('[data-sem-equipe]').exists()).toBe(true);
    expect(destino(wrapper.find('[data-escolher-quem-atende]')).name).toBe(
      'settings_inboxes_quem_atende'
    );
    expect(wrapper.find('[data-outro-canal]').exists()).toBe(false);
    expect(ConversationAPI.meta).not.toHaveBeenCalled();
  });

  describe('Facebook', () => {
    const montarPagina = () =>
      montar({ caixa: PAGINA, quemAtende: 'Ana Souza' });
    const seQuiser = wrapper =>
      wrapper.find('[data-se-quiser]').attributes('data-se-quiser');

    it('fala da Página e do Messenger, e o "oi" que não chegou pede outra pessoa, não o aplicativo', async () => {
      const wrapper = await montarPagina();
      expect(wrapper.find('h1').text()).toBe(
        'Pronto. Sua Página já atende por aqui'
      );
      expect(wrapper.find('[data-resumo]').text()).toContain('Loja Exemplo');
      expect(wrapper.find('[data-canal]').exists()).toBe(false);
      expect(wrapper.find('[data-conferir]').text()).toContain(
        'abrir a Página Loja Exemplo no Facebook'
      );
      await wrapper.find('[data-nao-chegou]').trigger('click');
      expect(wrapper.text()).toContain(
        'precisa sair do Facebook de outra pessoa'
      );
      expect(wrapper.text()).not.toContain('Ferramentas conectadas');
      expect(
        wrapper.find('[data-pedir-ajuda]').attributes('data-prefixo')
      ).toBe('CONECTAR_META.FACEBOOK.AJUDA');
    });

    it('leva ao Instagram só se a conta pode conectar e ainda não tem', async () => {
      estado.flags = ['channel_instagram'];
      const wrapper = await montarPagina();
      expect(seQuiser(wrapper)).toBe('instagram');
      expect(destino(wrapper.find('[data-se-quiser]')).params.sub_page).toBe(
        'instagram'
      );
      estado.caixas = [INSTAGRAM];
      expect(seQuiser(await montarPagina())).toBe('ajustar');
      estado.caixas = [];
      estado.flags = [];
      expect(seQuiser(await montarPagina())).toBe('ajustar');
      estado.flags = ['channel_instagram'];
      window.chatwootConfig = {};
      expect(seQuiser(await montarPagina())).toBe('ajustar');
    });
  });
});
