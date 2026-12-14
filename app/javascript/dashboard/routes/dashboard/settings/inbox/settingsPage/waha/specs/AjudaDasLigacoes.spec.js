import { mount } from '@vue/test-utils';
import LigacoesDaCaixaVisual from '../LigacoesDaCaixaVisual.vue';
import LigacoesDaCaixaCartao from '../LigacoesDaCaixaCartao.vue';

// #3731: o texto que manda falar com a equipe vem com o botão que leva até ela, com o pedido já escrito.
const ajuda = wrapper => wrapper.findComponent({ name: 'PedirAjudaAEquipe' });

describe('LigacoesDaCaixaVisual: o caminho até a equipe (#3731)', () => {
  const montar = props =>
    mount(LigacoesDaCaixaVisual, {
      props: { situacao: 'desligado', inbox: { id: 7 }, ...props },
      global: {
        stubs: {
          LigacoesSoNoCelular: true,
          Switch: true,
          PedirAjudaAEquipe: true,
        },
      },
    });

  it('não mudou: Tentar de novo e, logo abaixo, Pedir ajuda ao suporte', () => {
    const wrapper = montar({ situacao: 'erro' });
    expect(ajuda(wrapper).props('motivo')).toBe('NAO_MUDOU');
    expect(ajuda(wrapper).props('prefixo')).toBe(
      'LIGACAO_NO_PAINEL.CAIXA.AJUDA'
    );
  });

  it.each(['conta_sem_motor_proprio', 'motor_sem_ligacoes'])(
    'falta a equipe ativar (%s): o pedido vai pronto',
    motivo => {
      const wrapper = montar({ disponivel: false, motivo });
      expect(ajuda(wrapper).props('motivo')).toBe('PENDENTE');
    }
  );

  it('pausa do híbrido é da própria empresa: sem pedido à equipe', () => {
    const wrapper = montar({ disponivel: false, motivo: 'hibrido_pausado' });
    expect(ajuda(wrapper).exists()).toBe(false);
  });

  it('funcionando: sem pedido à equipe', () => {
    expect(ajuda(montar({ situacao: 'ligado', ligado: true })).exists()).toBe(
      false
    );
  });
});

describe('LigacoesDaCaixaCartao: o caminho até a equipe (#3731)', () => {
  it('não mudou: o aviso traz Tentar de novo e Pedir ajuda ao suporte', () => {
    const wrapper = mount(LigacoesDaCaixaCartao, {
      props: { situacao: 'erro', inbox: { id: 7 } },
      global: {
        stubs: {
          LigacoesSoNoCelular: true,
          PedirAjudaAEquipe: true,
          ChaveDaParte: true,
          BotaoAjustar: true,
        },
      },
    });
    expect(ajuda(wrapper).props('motivo')).toBe('NAO_MUDOU');
  });
});
