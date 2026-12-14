// Faixa "WhatsApp desconectado" na lista de uma caixa WAHA comum (#1941, item 5):
// consulta ao abrir e a cada 60 s, só nos estados que pedem ação, para quem vê a caixa;
// troca de caixa e saída da lista param a consulta; erro de rede ou recusa, sem faixa.
import { flushPromises, mount } from '@vue/test-utils';
import { createStore } from 'vuex';
import { nextTick } from 'vue';
import { INBOX_TYPES } from 'dashboard/helper/inbox';
import WahaInboxAPI from 'dashboard/api/wahaInbox';
import FaixaDoWhatsapp from '../faixa-whatsapp/FaixaDoWhatsapp.vue';
import enCanal from 'dashboard/i18n/locale/en/conversaCanal.json';
import ptCanal from 'dashboard/i18n/locale/pt_BR/conversaCanal.json';
import { INTERVALO_DA_CONSULTA } from '../faixa-whatsapp/useEstadoDaConexao';

const push = vi.fn();
vi.mock('vue-router', () => ({ useRouter: () => ({ push }) }));
vi.mock('dashboard/api/wahaInbox', () => ({ default: { status: vi.fn() } }));
// A rota das configurações abre? (flag e permissão da rota, usePodeAbrir)
const podeAbrir = vi.fn(() => true);
vi.mock('dashboard/components-next/sidebar/fork/usePodeAbrir', () => ({
  usePodeAbrir: () => ({ podeAbrir }),
}));

const CAIXA_WAHA = {
  id: 3,
  channel_type: INBOX_TYPES.API,
  waha_provider: true,
};
const OUTRA_WAHA = {
  id: 8,
  channel_type: INBOX_TYPES.API,
  waha_provider: true,
};
const CAIXA_API = {
  id: 4,
  channel_type: INBOX_TYPES.API,
  waha_provider: false,
};
const CAIXA_OFICIAL = { id: 5, channel_type: INBOX_TYPES.WHATSAPP };

const ADMIN = { accounts: [{ id: 1, permissions: ['administrator'] }] };
const AGENTE = { accounts: [{ id: 1, permissions: ['agent'] }] };
const GERENTE_DE_CAIXAS = {
  accounts: [{ id: 1, custom_role_id: 9, permissions: ['inbox_manage'] }],
};
const SO_VE_CAIXAS = {
  accounts: [{ id: 1, custom_role_id: 9, permissions: ['inbox_view'] }],
};

const loja = usuario =>
  createStore({
    getters: {
      getCurrentUser: () => usuario,
      getCurrentAccountId: () => 1,
    },
  });

const montar = ({ caixa = CAIXA_WAHA, usuario = ADMIN } = {}) =>
  mount(FaixaDoWhatsapp, {
    props: { caixa },
    global: { plugins: [loja(usuario)] },
  });

const responde = status =>
  WahaInboxAPI.status.mockResolvedValue({
    data: { status, connected: status === 'connected' },
  });

const recusa = status =>
  WahaInboxAPI.status.mockRejectedValue(
    Object.assign(new Error('recusada'), { response: { status } })
  );

const faixa = wrapper => wrapper.find('[data-faixa="whatsapp-desconectado"]');

beforeEach(() => {
  vi.useFakeTimers();
  WahaInboxAPI.status.mockReset();
  push.mockReset();
  podeAbrir.mockReset();
  podeAbrir.mockReturnValue(true);
});

afterEach(() => {
  vi.useRealTimers();
  vi.restoreAllMocks();
});

describe('FaixaDoWhatsapp (#1941)', () => {
  it.each([
    ['en', enCanal],
    ['pt_BR', ptCanal],
  ])('os textos existem em %s', (_, canal) => {
    const faixaTextos = canal.CONVERSA_CANAL.FAIXA_WHATSAPP;
    ['RECONECTAR', 'PECA_AO_ADMIN'].forEach(chave =>
      expect(faixaTextos[chave]).toBeTruthy()
    );
    const caiu = canal.CONVERSA_CANAL.WHATSAPP_CAIU;
    ['DESCONECTADO', 'NAO_CONECTADO'].forEach(chave =>
      expect(caiu[chave]).toBeTruthy()
    );
    ['ATE_RECONECTAR', 'ATE_CONECTAR', 'CONECTAR', 'PECA_PARA', 'OU'].forEach(
      chave => expect(caiu.FAIXA[chave]).toBeTruthy()
    );
  });

  // #3326: os três estados dizem a mesma coisa a quem atende: o WhatsApp está fora.
  it.each([['awaiting_scan'], ['failed'], ['disconnected']])(
    'mostra a faixa em %s, com o aviso e o botão',
    async status => {
      responde(status);
      const wrapper = montar();
      await flushPromises();

      expect(WahaInboxAPI.status).toHaveBeenCalledWith(CAIXA_WAHA.id);
      expect(faixa(wrapper).exists()).toBe(true);
      expect(wrapper.text()).toContain(
        'CONVERSA_CANAL.WHATSAPP_CAIU.DESCONECTADO'
      );
      expect(wrapper.text()).toContain(
        'CONVERSA_CANAL.WHATSAPP_CAIU.FAIXA.ATE_RECONECTAR'
      );
      expect(wrapper.get('button').text()).toBe(
        'CONVERSA_CANAL.FAIXA_WHATSAPP.RECONECTAR'
      );
    }
  );

  it.each(['connected', 'connecting', 'unknown', undefined])(
    'sem faixa em %s',
    async status => {
      responde(status);
      const wrapper = montar();
      await flushPromises();

      expect(WahaInboxAPI.status).toHaveBeenCalledTimes(1);
      expect(faixa(wrapper).exists()).toBe(false);
    }
  );

  it('o botão leva à aba de conexão da caixa', async () => {
    responde('disconnected');
    const wrapper = montar();
    await flushPromises();

    await wrapper.get('button').trigger('click');

    const destino = {
      name: 'settings_inbox_show',
      params: { accountId: 1, inboxId: CAIXA_WAHA.id, tab: 'connection' },
    };
    expect(podeAbrir).toHaveBeenCalledWith(destino);
    expect(push).toHaveBeenCalledWith(destino);
  });

  it('função personalizada que gerencia caixas vê o botão', async () => {
    responde('failed');
    const wrapper = montar({ usuario: GERENTE_DE_CAIXAS });
    await flushPromises();

    expect(wrapper.find('button').exists()).toBe(true);
  });

  it.each([
    ['função que só vê caixas', SO_VE_CAIXAS, true],
    ['administrador com a rota fechada (flag desligada)', ADMIN, false],
  ])('%s: faixa sem botão', async (_, usuario, rotaAbre) => {
    podeAbrir.mockReturnValue(rotaAbre);
    responde('disconnected');
    const wrapper = montar({ usuario });
    await flushPromises();

    expect(faixa(wrapper).exists()).toBe(true);
    expect(wrapper.find('button').exists()).toBe(false);
    expect(wrapper.text()).toContain(
      'CONVERSA_CANAL.FAIXA_WHATSAPP.PECA_AO_ADMIN'
    );
  });

  it('agente sem acesso às configurações vê a faixa sem botão', async () => {
    responde('disconnected');
    const wrapper = montar({ usuario: AGENTE });
    await flushPromises();

    expect(faixa(wrapper).exists()).toBe(true);
    expect(wrapper.find('button').exists()).toBe(false);
    expect(wrapper.text()).toContain(
      'CONVERSA_CANAL.FAIXA_WHATSAPP.PECA_AO_ADMIN'
    );
  });

  it.each([
    ['sem caixa', null],
    ['caixa API sem WAHA', CAIXA_API],
    ['WhatsApp oficial', CAIXA_OFICIAL],
    ['caixa ainda não carregada', {}],
  ])('%s: não consulta e não mostra', async (_, caixa) => {
    responde('disconnected');
    const wrapper = montar({ caixa });
    await flushPromises();
    vi.advanceTimersByTime(INTERVALO_DA_CONSULTA * 2);
    await flushPromises();

    expect(WahaInboxAPI.status).not.toHaveBeenCalled();
    expect(faixa(wrapper).exists()).toBe(false);
  });

  it('caixa que carrega depois da lista: consulta quando chega', async () => {
    responde('awaiting_scan');
    const wrapper = montar({ caixa: {} });
    await flushPromises();
    expect(WahaInboxAPI.status).not.toHaveBeenCalled();

    await wrapper.setProps({ caixa: CAIXA_WAHA });
    await flushPromises();

    expect(WahaInboxAPI.status).toHaveBeenCalledWith(CAIXA_WAHA.id);
    expect(faixa(wrapper).exists()).toBe(true);
  });

  it('consulta de novo a cada 60 s e acompanha o estado', async () => {
    responde('connected');
    const wrapper = montar();
    await flushPromises();
    expect(faixa(wrapper).exists()).toBe(false);

    responde('disconnected');
    vi.advanceTimersByTime(INTERVALO_DA_CONSULTA - 1);
    await flushPromises();
    expect(WahaInboxAPI.status).toHaveBeenCalledTimes(1);

    vi.advanceTimersByTime(1);
    await flushPromises();
    expect(WahaInboxAPI.status).toHaveBeenCalledTimes(2);
    expect(faixa(wrapper).exists()).toBe(true);

    responde('connected');
    vi.advanceTimersByTime(INTERVALO_DA_CONSULTA);
    await flushPromises();
    expect(WahaInboxAPI.status).toHaveBeenCalledTimes(3);
    expect(faixa(wrapper).exists()).toBe(false);
  });

  it('para de consultar ao sair da lista', async () => {
    responde('disconnected');
    const wrapper = montar();
    await flushPromises();

    wrapper.unmount();
    vi.advanceTimersByTime(INTERVALO_DA_CONSULTA * 3);
    await flushPromises();

    expect(WahaInboxAPI.status).toHaveBeenCalledTimes(1);
  });

  describe('com a aba escondida (#3388)', () => {
    const aba = escondida => {
      vi.spyOn(document, 'hidden', 'get').mockReturnValue(escondida);
      document.dispatchEvent(new Event('visibilitychange'));
    };

    it('não consulta, e ao voltar consulta uma vez e segue no ritmo de sempre', async () => {
      responde('connected');
      const wrapper = montar();
      await flushPromises();
      aba(true);
      vi.advanceTimersByTime(INTERVALO_DA_CONSULTA * 5);
      await flushPromises();
      expect(WahaInboxAPI.status).toHaveBeenCalledTimes(1);

      responde('disconnected');
      aba(false);
      await flushPromises();
      expect(WahaInboxAPI.status).toHaveBeenCalledTimes(2);
      expect(faixa(wrapper).exists()).toBe(true);

      vi.advanceTimersByTime(INTERVALO_DA_CONSULTA);
      await flushPromises();
      expect(WahaInboxAPI.status).toHaveBeenCalledTimes(3);
    });

    it('ida e volta antes da vez dela não gera consulta a mais', async () => {
      responde('connected');
      montar();
      await flushPromises();
      aba(true);
      vi.advanceTimersByTime(INTERVALO_DA_CONSULTA / 2);
      aba(false);
      await flushPromises();

      expect(WahaInboxAPI.status).toHaveBeenCalledTimes(1);
    });

    it('lista aberta numa aba escondida: consulta só quando a pessoa chega', async () => {
      aba(true);
      responde('disconnected');
      const wrapper = montar();
      await flushPromises();
      expect(WahaInboxAPI.status).not.toHaveBeenCalled();

      aba(false);
      await flushPromises();
      expect(WahaInboxAPI.status).toHaveBeenCalledTimes(1);
      expect(faixa(wrapper).exists()).toBe(true);
    });

    it('saiu da lista com a aba escondida: ao voltar, não consulta', async () => {
      responde('connected');
      const wrapper = montar();
      await flushPromises();
      aba(true);
      vi.advanceTimersByTime(INTERVALO_DA_CONSULTA);
      wrapper.unmount();
      aba(false);
      await flushPromises();

      expect(WahaInboxAPI.status).toHaveBeenCalledTimes(1);
    });
  });

  it('troca de caixa: para a antiga, consulta a nova e some com a faixa', async () => {
    responde('disconnected');
    const wrapper = montar();
    await flushPromises();
    expect(faixa(wrapper).exists()).toBe(true);

    responde('connected');
    await wrapper.setProps({ caixa: OUTRA_WAHA });
    await flushPromises();
    expect(faixa(wrapper).exists()).toBe(false);
    expect(WahaInboxAPI.status).toHaveBeenLastCalledWith(OUTRA_WAHA.id);

    vi.advanceTimersByTime(INTERVALO_DA_CONSULTA);
    await flushPromises();
    const ids = WahaInboxAPI.status.mock.calls.map(([id]) => id);
    expect(ids).toEqual([CAIXA_WAHA.id, OUTRA_WAHA.id, OUTRA_WAHA.id]);
  });

  it('trocar para uma caixa que não é WAHA para a consulta', async () => {
    responde('disconnected');
    const wrapper = montar();
    await flushPromises();

    await wrapper.setProps({ caixa: CAIXA_OFICIAL });
    await nextTick();
    expect(faixa(wrapper).exists()).toBe(false);

    vi.advanceTimersByTime(INTERVALO_DA_CONSULTA * 2);
    await flushPromises();
    expect(WahaInboxAPI.status).toHaveBeenCalledTimes(1);
  });

  it('resposta atrasada da caixa antiga não pinta a faixa da nova', async () => {
    let responderAntiga;
    WahaInboxAPI.status.mockImplementationOnce(
      () =>
        new Promise(resolve => {
          responderAntiga = resolve;
        })
    );
    const wrapper = montar();

    responde('connected');
    await wrapper.setProps({ caixa: OUTRA_WAHA });
    await flushPromises();

    responderAntiga({ data: { status: 'disconnected', connected: false } });
    await flushPromises();

    expect(faixa(wrapper).exists()).toBe(false);
  });

  it('erro de rede: sem faixa, e tenta de novo na próxima volta', async () => {
    responde('disconnected');
    const wrapper = montar();
    await flushPromises();
    expect(faixa(wrapper).exists()).toBe(true);

    WahaInboxAPI.status.mockRejectedValue(new Error('Network Error'));
    vi.advanceTimersByTime(INTERVALO_DA_CONSULTA);
    await flushPromises();
    expect(faixa(wrapper).exists()).toBe(false);

    responde('disconnected');
    vi.advanceTimersByTime(INTERVALO_DA_CONSULTA);
    await flushPromises();
    expect(WahaInboxAPI.status).toHaveBeenCalledTimes(3);
    expect(faixa(wrapper).exists()).toBe(true);
  });

  it('erro do servidor (500): sem faixa, e continua consultando', async () => {
    recusa(500);
    const wrapper = montar();
    await flushPromises();
    expect(faixa(wrapper).exists()).toBe(false);

    responde('failed');
    vi.advanceTimersByTime(INTERVALO_DA_CONSULTA);
    await flushPromises();
    expect(faixa(wrapper).exists()).toBe(true);
  });

  it.each([401, 403, 404, 422])(
    'recusa %s: sem faixa e sem novas consultas',
    async status => {
      recusa(status);
      const wrapper = montar();
      await flushPromises();
      vi.advanceTimersByTime(INTERVALO_DA_CONSULTA * 3);
      await flushPromises();

      expect(faixa(wrapper).exists()).toBe(false);
      expect(WahaInboxAPI.status).toHaveBeenCalledTimes(1);
    }
  );

  describe('#3326: quem reconecta e a quem pedir', () => {
    const respondeCom = extra =>
      WahaInboxAPI.status.mockResolvedValue({
        data: { status: 'disconnected', connected: false, ...extra },
      });

    it.each(['convite', 'membro'])(
      'pelo caminho %s: o botão leva à tela da caixa',
      async caminho => {
        respondeCom({ reconnect_via: caminho, ask_names: [] });
        const wrapper = montar({ usuario: AGENTE });
        await flushPromises();
        await wrapper.get('button').trigger('click');

        expect(push).toHaveBeenCalledWith({
          name: 'autonomia_invite_connection',
          params: { accountId: 1, inboxId: CAIXA_WAHA.id },
        });
      }
    );

    it('sem caminho: diz a quem pedir, pelo nome', async () => {
      respondeCom({ reconnect_via: null, ask_names: ['Carla', 'Paulo'] });
      const wrapper = montar({ usuario: SO_VE_CAIXAS });
      await flushPromises();

      expect(wrapper.find('button').exists()).toBe(false);
      expect(wrapper.text()).toContain(
        'CONVERSA_CANAL.WHATSAPP_CAIU.FAIXA.PECA_PARA'
      );
    });

    it('caixa nunca vista conectada: pede para conectar, sem data', async () => {
      respondeCom({});
      const wrapper = montar({
        caixa: { ...CAIXA_WAHA, waha_desconectada: true },
      });
      await flushPromises();

      expect(wrapper.text()).toContain(
        'CONVERSA_CANAL.WHATSAPP_CAIU.NAO_CONECTADO'
      );
      expect(wrapper.text()).not.toContain('DESDE');
      expect(wrapper.get('button').text()).toBe(
        'CONVERSA_CANAL.WHATSAPP_CAIU.FAIXA.CONECTAR'
      );
    });

    it('trocar de caixa não leva o caminho da anterior', async () => {
      respondeCom({ reconnect_via: 'membro', ask_names: [] });
      const wrapper = montar({ usuario: AGENTE });
      await flushPromises();
      expect(wrapper.find('button').exists()).toBe(true);

      respondeCom({ reconnect_via: null, ask_names: [] });
      await wrapper.setProps({ caixa: OUTRA_WAHA });
      await flushPromises();
      expect(wrapper.find('button').exists()).toBe(false);
    });
  });

  // #3419: número bloqueado pelo WhatsApp e problema do nosso lado têm faixa própria: reconectar não resolve.
  describe('#3419: bloqueado e problema do nosso lado', () => {
    const BLOQUEIO = 'CONVERSA_CANAL.WHATSAPP_BLOQUEADO';
    const bloqueada = ate =>
      WahaInboxAPI.status.mockResolvedValue({
        data: { status: 'banned', connected: false, banned_until: ate },
      });

    it('bloqueado com prazo: diz até quando e leva à tela que explica', async () => {
      bloqueada(Math.floor(Date.now() / 1000) + 4 * 60 * 60);
      const wrapper = montar();
      await flushPromises();

      const bloqueio = wrapper.find('[data-faixa="whatsapp-bloqueado"]');
      expect(bloqueio.exists()).toBe(true);
      expect(faixa(wrapper).exists()).toBe(false);
      expect(bloqueio.text()).toContain(`${BLOQUEIO}.TITULO_ATE`);
      expect(bloqueio.text()).not.toContain(`${BLOQUEIO}.SEM_PRAZO`);
      expect(wrapper.get('button').text()).toBe(`${BLOQUEIO}.FAIXA.VER`);
    });

    it('bloqueado sem prazo: diz que o WhatsApp não informou', async () => {
      bloqueada(null);
      const wrapper = montar();
      await flushPromises();

      const bloqueio = wrapper.find('[data-faixa="whatsapp-bloqueado"]');
      expect(bloqueio.text()).toContain(`${BLOQUEIO}.TITULO`);
      expect(bloqueio.text()).toContain(`${BLOQUEIO}.SEM_PRAZO`);
    });

    it('o prazo passou e o WhatsApp não liberou: não repete o horário', async () => {
      bloqueada(Math.floor(Date.now() / 1000) - 60 * 60);
      const wrapper = montar();
      await flushPromises();

      const bloqueio = wrapper.find('[data-faixa="whatsapp-bloqueado"]');
      expect(bloqueio.text()).not.toContain(`${BLOQUEIO}.TITULO_ATE`);
      expect(bloqueio.text()).toContain(`${BLOQUEIO}.FAIXA.CONFERINDO`);
    });

    it('problema do nosso lado: faixa amarela, sem botão', async () => {
      responde('engine_issue');
      const wrapper = montar();
      await flushPromises();

      expect(wrapper.find('[data-faixa="whatsapp-nosso-lado"]').exists()).toBe(
        true
      );
      expect(wrapper.text()).toContain(`${BLOQUEIO}.NOSSO_LADO.TITULO`);
      expect(wrapper.find('button').exists()).toBe(false);
    });

    it('caixa esperando o IP: faixa amarela, o que fazer até lá, sem botão', async () => {
      responde('preparing');
      const wrapper = montar();
      await flushPromises();

      const preparando = wrapper.find('[data-faixa="whatsapp-preparando"]');
      expect(preparando.exists()).toBe(true);
      expect(preparando.text()).toContain(
        'CONVERSA_CANAL.WHATSAPP_PREPARANDO.TITULO'
      );
      expect(preparando.text()).toContain(`${BLOQUEIO}.NOSSO_LADO.CELULAR`);
      expect(wrapper.find('button').exists()).toBe(false);
    });
  });
});
