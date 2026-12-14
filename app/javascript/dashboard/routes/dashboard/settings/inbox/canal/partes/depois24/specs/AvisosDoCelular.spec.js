// #3762 — o mesmo número em outro canal: quem muda vai direto ao Apagar de cada canal; quem só vê pede para apagar com o
// e-mail pronto e pode abrir o outro canal para ler.
import { mount, RouterLinkStub } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import AvisosDoCelular from '../AvisosDoCelular.vue';

withFullI18n('pt_BR');

vi.mock('dashboard/composables/useAccount', async () => {
  const { ref } = await import('vue');
  return { useAccount: () => ({ currentAccount: ref({ timezone: 'UTC' }) }) };
});

const montar = (outros, { provide = {}, onde = 'topo' } = {}) =>
  mount(AvisosDoCelular, {
    props: {
      estado: { same_number_inboxes: outros },
      agora: 0,
      contaId: '7',
      caixa: { id: 4, name: 'WhatsApp oficial Loja' },
      onde,
    },
    global: {
      provide,
      stubs: {
        RouterLink: RouterLinkStub,
        PedirAjudaAEquipe: {
          props: ['motivo', 'prefixo'],
          template:
            '<button data-pedir-ajuda>{{ prefixo }}.{{ motivo }}</button>',
        },
      },
    },
  });
const aviso = wrapper => wrapper.find('[data-aviso-mesmo-numero]');

describe('AvisosDoCelular: o mesmo número em outro canal (#3762)', () => {
  it('um canal: o nome só no botão, que cai no Apagar daquele canal', () => {
    const quadro = aviso(montar([{ id: 12, nome: 'Loja Sul' }]));
    expect(quadro.text()).toContain(
      'Este número também está conectado em outro canal'
    );
    expect(quadro.text()).toContain('Não usa mais o outro? Abra e apague.');
    const botoes = quadro.findAllComponents(RouterLinkStub);
    expect(botoes).toHaveLength(1);
    expect(botoes[0].text()).toBe('Abrir Loja Sul');
    expect(botoes[0].props('to')).toEqual({
      name: 'settings_inbox_show',
      params: { accountId: '7', inboxId: 12, tab: 'mais-ajustes' },
      query: { apagar: '1' },
    });
  });

  it('mais de um canal: a conta no título e um botão por canal', () => {
    const quadro = aviso(
      montar([
        { id: 12, nome: 'Loja Sul' },
        { id: 15, nome: 'Loja Norte' },
      ])
    );
    expect(quadro.text()).toContain('conectado em mais 2 canais');
    expect(quadro.text()).toContain('Abra o que você não usa mais e apague.');
    const botoes = quadro.findAllComponents(RouterLinkStub);
    expect(botoes.map(botao => botao.text())).toEqual([
      'Abrir Loja Sul',
      'Abrir Loja Norte',
    ]);
    expect(botoes[1].props('to').params.inboxId).toBe(15);
  });

  it('quem só vê: o e-mail pronto ao administrador e o outro canal só para abrir', () => {
    const quadro = aviso(
      montar([{ id: 12, nome: 'Loja Sul' }], {
        provide: {
          canalSoPodeVer: true,
          canalPedidoAoAdmin: {
            nome: 'Bruno',
            email: 'bruno#suporte@exemplo.com',
            endereco: 'mailto:bruno@exemplo.com',
          },
        },
      })
    );
    expect(quadro.text()).toContain('peça para apagar');
    const pedir = quadro.find('[data-pedir-para-apagar]');
    expect(pedir.text()).toBe('Pedir a Bruno para apagar');
    // O # do e-mail vai codificado: senão viraria o fim do endereço e o pedido sairia sem assunto nem texto.
    expect(
      pedir
        .attributes('href')
        .startsWith('mailto:bruno%23suporte@exemplo.com?subject=')
    ).toBe(true);
    const endereco = decodeURIComponent(pedir.attributes('href'));
    expect(endereco).toContain('“WhatsApp oficial Loja”');
    expect(endereco).toContain('“Loja Sul”');
    const abrir = quadro.findComponent(RouterLinkStub);
    expect(abrir.props('to')).toEqual({
      name: 'settings_inbox_show',
      params: { accountId: '7', inboxId: 12 },
    });
  });

  it('quem só vê, sem administrador com e-mail: o pedido de ajuda à equipe', () => {
    const quadro = aviso(
      montar([{ id: 12, nome: 'Loja Sul' }], {
        provide: { canalSoPodeVer: true },
      })
    );
    expect(quadro.find('[data-pedir-para-apagar]').exists()).toBe(false);
    expect(quadro.find('[data-pedir-ajuda]').text()).toBe(
      'CANAL_24H.AJUDA.MESMO_NUMERO_SO_VER'
    );
  });

  it('sem outro canal que a pessoa abra: nenhum aviso', () => {
    expect(aviso(montar([])).exists()).toBe(false);
  });

  it('a linha da frente não repete o aviso', () => {
    expect(
      aviso(montar([{ id: 12, nome: 'Loja Sul' }], { onde: 'frente' })).exists()
    ).toBe(false);
  });
});
