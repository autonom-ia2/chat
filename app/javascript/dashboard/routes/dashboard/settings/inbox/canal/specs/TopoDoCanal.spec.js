// #3763 — "Com alerta" só tem o que dizer pelo aviso. Sem ele (quem só vê, dentro da parte Depois de 24 horas, lê o
// alerta na própria parte), o topo fica só com o selo, sem cartão vazio.
import { shallowMount } from '@vue/test-utils';
import { guardarVolta } from 'dashboard/routes/dashboard/autonomia/agentes/utils/voltaAoAgente';
import TopoDoCanal from '../TopoDoCanal.vue';

const rota = vi.hoisted(() => ({ params: { accountId: 1 }, query: {} }));
vi.mock('vue-router', async original => ({
  ...(await original()),
  useRoute: () => rota,
}));
vi.mock('vue-i18n', async original => ({
  ...(await original()),
  useI18n: () => ({ t: (chave, { nome } = {}) => nome || chave }),
}));

const montar = props =>
  shallowMount(TopoDoCanal, {
    props: {
      caixa: { id: 4, name: 'WhatsApp', channel_type: 'Channel::Whatsapp' },
      agora: 0,
      enxuto: true,
      ...props,
    },
    global: { mocks: { $t: chave => chave }, stubs: { RouterLink: true } },
  });

describe('TopoDoCanal', () => {
  it('shows no empty card for an alert without its notice', () => {
    const cartao = montar({ estado: 'com_alerta' }).findComponent({
      name: 'CartaoDoProblema',
    });

    expect(cartao.exists()).toBe(false);
  });

  it('keeps the card when the alert has its notice', () => {
    const aviso = { estado: 'com_alerta', titulo: 'T', texto: 'X' };
    const cartao = montar({ estado: 'com_alerta', aviso }).findComponent({
      name: 'CartaoDoProblema',
    });

    expect(cartao.exists()).toBe(true);
  });

  it('keeps the card for a problem that speaks for itself', () => {
    const cartao = montar({ estado: 'caiu' }).findComponent({
      name: 'CartaoDoProblema',
    });

    expect(cartao.exists()).toBe(true);
  });

  // #4147
  it('takes whoever came from the agent back to it once the channel works', () => {
    guardarVolta({ conta: 1, passo: 'conectar', id: 7, nome: 'Clara' });
    const naVisaoGeral = (estado, conexaoResponde = false) => {
      const tela = shallowMount(TopoDoCanal, {
        props: {
          caixa: { id: 4, name: 'WhatsApp', channel_type: 'Channel::Whatsapp' },
          agora: 0,
          estado,
          conexaoResponde,
        },
        global: {
          mocks: { $t: chave => chave },
          stubs: {
            CanaisHeroi: { template: '<div><slot name="acao" /></div>' },
            RouterLink: {
              props: ['to'],
              template: '<a :data-rota="to.name"><slot /></a>',
            },
          },
        },
      });
      return {
        voltar: tela.get('[data-voltar]').attributes('data-rota'),
        botao: tela.find('[data-voltar-ao-agente]').exists(),
      };
    };
    expect(naVisaoGeral('funcionando')).toEqual({
      voltar: 'settings_inbox_list',
      botao: false,
    });
    rota.query = { de: 'agente' };
    expect(naVisaoGeral('pede_login')).toEqual({
      voltar: 'autonomia_agent_panel',
      botao: false,
    });
    expect(naVisaoGeral('funcionando')).toEqual({
      voltar: 'autonomia_agent_panel',
      botao: true,
    });
    // The "Pronto" card just below already has both buttons.
    expect(naVisaoGeral('funcionando', true).botao).toBe(false);
    rota.query = {};
    window.sessionStorage.clear();
  });
});
