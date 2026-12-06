// #3326 — o WhatsApp de uma caixa caiu: a data na faixa, a faixa curta da lista geral, o sinal no menu e o aviso do sino.
import { mount } from '@vue/test-utils';
import { createStore } from 'vuex';
import { createI18n } from 'vue-i18n';
import ptCanal from 'dashboard/i18n/locale/pt_BR/conversaCanal.json';
import enCanal from 'dashboard/i18n/locale/en/conversaCanal.json';
import CaixasForaDoAr from '../faixa-whatsapp/CaixasForaDoAr.vue';
import SinalDoWhatsapp from 'dashboard/components-next/sidebar/fork/SinalDoWhatsapp.vue';
import { desdeQuando } from '../faixa-whatsapp/desdeQuando';
import { abrirAvisoDaConexao } from '../faixa-whatsapp/avisoDaConexao';

const push = vi.fn();
vi.mock('vue-router', () => ({ useRouter: () => ({ push }) }));
vi.mock('dashboard/helper/sentryPrivacy', () => ({
  reportarSemDados: vi.fn(),
}));

const t = vi.fn((chave, valores) => `${chave}|${JSON.stringify(valores)}`);
const NS = 'CONVERSA_CANAL.WHATSAPP_CAIU.DESDE';
const FUSO = 'America/Sao_Paulo';
const em = texto => new Date(`${texto}-03:00`).getTime();
const AGORA = em('2026-12-03T09:20:00');

const caixa = (id, extra = {}) => ({
  id,
  name: `Caixa ${id}`,
  waha_desconectada: true,
  waha_desconectada_desde: em('2026-12-02T14:05:00') / 1000,
  ...extra,
});

const montar = (componente, caixas, props = {}) =>
  mount(componente, {
    props,
    global: {
      plugins: [
        createStore({
          getters: {
            'inboxes/getInboxes': () => caixas,
            getCurrentAccountId: () => 1,
          },
        }),
      ],
    },
  });

beforeEach(() => push.mockReset());

describe('desdeQuando', () => {
  const frase = (quando, locale = 'pt_BR') => {
    const i18n = createI18n({
      legacy: false,
      locale,
      messages: { pt_BR: ptCanal, en: enCanal },
    });
    return desdeQuando(em(quando) / 1000, {
      fuso: FUSO,
      locale,
      t: i18n.global.t,
      agora: AGORA,
    });
  };

  it.each([
    ['2026-12-03T08:05:00', 'Desde hoje, às 8h05'],
    ['2026-12-02T23:59:00', 'Desde ontem, às 23h59'],
    ['2026-11-27T10:00:00', 'Desde 27 de novembro, às 10h00'],
    ['2026-11-26T10:00:00', 'Desde 26 de novembro, há 1 semana'],
    ['2026-11-12T13:40:00', 'Desde 12 de novembro, há 3 semanas'],
  ])('%s: %s', (quando, esperado) => {
    expect(frase(quando)).toBe(esperado);
  });

  it('em inglês', () => {
    expect(frase('2026-11-12T13:40:00', 'en')).toBe(
      'Since November 12, 3 weeks ago'
    );
  });

  it('o dia é o do fuso da conta, não o do aparelho', () => {
    // 23h30 do dia 2 em São Paulo já é dia 3 em Lisboa.
    const opcoes = { locale: 'pt_BR', t, agora: AGORA };
    const epoch = em('2026-12-02T23:30:00') / 1000;
    expect(desdeQuando(epoch, { ...opcoes, fuso: FUSO })).toContain(
      `${NS}.ONTEM`
    );
    expect(desdeQuando(epoch, { ...opcoes, fuso: 'Europe/Lisbon' })).toContain(
      `${NS}.HOJE`
    );
  });

  it('sem data, sem frase', () => {
    expect(desdeQuando(null, { fuso: FUSO, locale: 'pt_BR', t })).toBe('');
  });
});

describe('CaixasForaDoAr, na lista geral', () => {
  const faixa = wrapper => wrapper.find('[data-faixa="caixas-fora"]');

  it('nenhuma caixa fora: nada na tela', () => {
    const wrapper = montar(CaixasForaDoAr, [
      { id: 1, name: 'E-mail' },
      caixa(2, { waha_desconectada: false }),
    ]);
    expect(faixa(wrapper).exists()).toBe(false);
  });

  it('caixa que já estava fora no lançamento não entra', () => {
    const wrapper = montar(CaixasForaDoAr, [
      caixa(2, { waha_desconectada_desde: null }),
    ]);
    expect(faixa(wrapper).exists()).toBe(false);
  });

  it('até duas: uma faixa por caixa, e "Ver" abre a caixa', async () => {
    const wrapper = montar(CaixasForaDoAr, [caixa(2), caixa(3)]);
    expect(wrapper.text()).toContain('Caixa 2');
    expect(wrapper.text()).toContain('Caixa 3');

    await wrapper.findAll('button')[1].trigger('click');
    expect(push).toHaveBeenCalledWith({
      name: 'inbox_dashboard',
      params: { accountId: 1, inbox_id: 3 },
    });
  });

  it('três ou mais: uma faixa só, que abre e fecha a lista', async () => {
    const wrapper = montar(CaixasForaDoAr, [caixa(2), caixa(3), caixa(4)]);
    expect(wrapper.text()).toContain(
      'CONVERSA_CANAL.WHATSAPP_CAIU.LISTA.VARIAS'
    );
    expect(wrapper.text()).not.toContain('Caixa 2');

    await wrapper.get('button').trigger('click');
    expect(wrapper.text()).toContain('Caixa 4');

    await wrapper.get('button').trigger('click');
    expect(wrapper.text()).not.toContain('Caixa 4');
  });
});

describe('SinalDoWhatsapp, no menu', () => {
  it('nenhuma caixa fora: nada', () => {
    const wrapper = montar(SinalDoWhatsapp, [
      caixa(2, { waha_desconectada: false }),
    ]);
    expect(wrapper.find('[data-sinal]').exists()).toBe(false);
  });

  it('em texto: desconectado quando alguma tem data', () => {
    const wrapper = montar(SinalDoWhatsapp, [
      caixa(2, { waha_desconectada_desde: null }),
      caixa(3),
    ]);
    expect(wrapper.get('[data-sinal="whatsapp"]').text()).toBe(
      'CONVERSA_CANAL.WHATSAPP_CAIU.DESCONECTADO'
    );
  });

  it('em texto: não conectado quando só há caixas sem data', () => {
    const wrapper = montar(SinalDoWhatsapp, [
      caixa(2, { waha_desconectada_desde: null }),
    ]);
    expect(wrapper.get('[data-sinal="whatsapp"]').text()).toBe(
      'CONVERSA_CANAL.WHATSAPP_CAIU.NAO_CONECTADO'
    );
  });

  // #3419: o motivo da queda, quando todas as caixas fora caíram pelo mesmo.
  it('em texto: bloqueado pelo WhatsApp, em vermelho', () => {
    const wrapper = montar(SinalDoWhatsapp, [
      caixa(2, { waha_motivo: 'banned' }),
    ]);
    const sinal = wrapper.get('[data-sinal="whatsapp"]');
    expect(sinal.text()).toBe(
      'CONVERSA_CANAL.WHATSAPP_BLOQUEADO.MENU.BLOQUEADO'
    );
    expect(sinal.classes()).toContain('text-n-ruby-11');
  });

  it('em texto e em ponto: problema do nosso lado vem em amarelo', () => {
    const caixas = [caixa(2, { waha_motivo: 'engine_issue' })];
    const texto = montar(SinalDoWhatsapp, caixas).get(
      '[data-sinal="whatsapp"]'
    );
    expect(texto.text()).toBe(
      'CONVERSA_CANAL.WHATSAPP_BLOQUEADO.MENU.EM_CONSERTO'
    );
    expect(texto.classes()).toContain('text-n-amber-11');
    const ponto = montar(SinalDoWhatsapp, caixas, { ponto: true });
    expect(ponto.get('[data-sinal="whatsapp-ponto"]').classes()).toContain(
      'bg-n-amber-11'
    );
  });

  it('motivos diferentes: o texto de sempre', () => {
    const wrapper = montar(SinalDoWhatsapp, [
      caixa(2, { waha_motivo: 'banned' }),
      caixa(3),
    ]);
    expect(wrapper.get('[data-sinal="whatsapp"]').text()).toBe(
      'CONVERSA_CANAL.WHATSAPP_CAIU.DESCONECTADO'
    );
  });

  it('em ponto: não é lido pelo leitor de tela', () => {
    const wrapper = montar(SinalDoWhatsapp, [caixa(2)], { ponto: true });
    expect(
      wrapper.get('[data-sinal="whatsapp-ponto"]').attributes('aria-hidden')
    ).toBe('true');
  });
});

describe('o aviso do sino', () => {
  const aviso = {
    id: 81,
    primaryActorId: 5,
    primaryActorType: 'Waha::Conexao',
    primaryActor: { id: 5, inboxId: 3 },
  };
  const abrir = dispatch =>
    abrirAvisoDaConexao(aviso, {
      store: { dispatch },
      router: { push },
      route: { params: { accountId: '1' } },
      meta: { value: { unreadCount: 2 } },
    });
  const destino = {
    name: 'inbox_dashboard',
    params: { accountId: '1', inbox_id: 3 },
  };

  it('marca como lido e abre a caixa', async () => {
    const dispatch = vi.fn().mockResolvedValue();
    await abrir(dispatch);

    expect(dispatch).toHaveBeenCalledWith('notifications/read', {
      id: 81,
      primaryActorId: 5,
      primaryActorType: 'Waha::Conexao',
      unreadCount: 2,
    });
    expect(push).toHaveBeenCalledWith(destino);
  });

  it('não deu para marcar como lido: a caixa abre mesmo assim', async () => {
    await abrir(vi.fn().mockRejectedValue(new Error('rede')));
    expect(push).toHaveBeenCalledWith(destino);
  });
});
