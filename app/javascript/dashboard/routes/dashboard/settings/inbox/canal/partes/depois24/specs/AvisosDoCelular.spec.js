// #3762 — o mesmo número em outro canal: cada canal que a pessoa abre vira um "Abrir <nome>" que leva direto a ele.
import { mount, RouterLinkStub } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import AvisosDoCelular from '../AvisosDoCelular.vue';

withFullI18n('pt_BR');

vi.mock('dashboard/composables/useAccount', async () => {
  const { ref } = await import('vue');
  return { useAccount: () => ({ currentAccount: ref({ timezone: 'UTC' }) }) };
});

const montar = (outros, provide = {}) =>
  mount(AvisosDoCelular, {
    props: {
      estado: { same_number_inboxes: outros },
      agora: 0,
      contaId: '7',
    },
    global: { provide, stubs: { RouterLink: RouterLinkStub } },
  });

describe('AvisosDoCelular: o mesmo número em outro canal (#3762)', () => {
  it('um canal: o nome no título e o botão que abre aquele canal', () => {
    const aviso = montar([{ id: 12, nome: 'Loja Sul' }]).find(
      '[data-aviso-mesmo-numero]'
    );
    expect(aviso.text()).toContain(
      'Este número também está conectado em outro canal: Loja Sul'
    );
    expect(aviso.text()).toContain('abra-o e apague-o no fim de Mais ajustes');
    const botoes = aviso.findAllComponents(RouterLinkStub);
    expect(botoes).toHaveLength(1);
    expect(botoes[0].text()).toBe('Abrir Loja Sul');
    expect(botoes[0].props('to')).toEqual({
      name: 'settings_inbox_show',
      params: { accountId: '7', inboxId: 12 },
    });
  });

  it('mais de um canal: um botão por canal, no plural', () => {
    const aviso = montar([
      { id: 12, nome: 'Loja Sul' },
      { id: 15, nome: 'Loja Norte' },
    ]).find('[data-aviso-mesmo-numero]');
    expect(aviso.text()).toContain(
      'conectado em outros canais: Loja Sul, Loja Norte'
    );
    expect(aviso.text()).toContain('Abra cada canal');
    const botoes = aviso.findAllComponents(RouterLinkStub);
    expect(botoes.map(botao => botao.text())).toEqual([
      'Abrir Loja Sul',
      'Abrir Loja Norte',
    ]);
    expect(botoes[1].props('to').params.inboxId).toBe(15);
  });

  it('sem outro canal que a pessoa abra: nenhum aviso', () => {
    expect(montar([]).find('[data-aviso-mesmo-numero]').exists()).toBe(false);
  });

  it('a linha da frente não repete o aviso', () => {
    const wrapper = mount(AvisosDoCelular, {
      props: {
        estado: { same_number_inboxes: [{ id: 12, nome: 'Loja Sul' }] },
        agora: 0,
        contaId: '7',
        onde: 'frente',
      },
      global: { stubs: { RouterLink: RouterLinkStub } },
    });
    expect(wrapper.find('[data-aviso-mesmo-numero]').exists()).toBe(false);
  });
});
