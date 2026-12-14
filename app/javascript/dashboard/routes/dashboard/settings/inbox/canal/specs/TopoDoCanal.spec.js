// #3763 — "Com alerta" só tem o que dizer pelo aviso. Sem ele (quem só vê, dentro da parte Depois de 24 horas, lê o
// alerta na própria parte), o topo fica só com o selo, sem cartão vazio.
import { shallowMount } from '@vue/test-utils';
import TopoDoCanal from '../TopoDoCanal.vue';

vi.mock('vue-router', async original => ({
  ...(await original()),
  useRoute: () => ({ params: { accountId: 1 } }),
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
});
