import { mount } from '@vue/test-utils';
import LigacoesSoNoCelular from '../LigacoesSoNoCelular.vue';
import LigacoesDaCaixaVisual from '../LigacoesDaCaixaVisual.vue';
import LigacoesDaCaixaCartao from '../LigacoesDaCaixaCartao.vue';

// #3748: no WhatsApp oficial com o celular conectado, a ligação que o cliente faz do celular dele toca só no celular da
// empresa. A tela não promete tocar aqui e mostra o caminho a quem pode decidir.
describe('LigacoesSoNoCelular (#3748)', () => {
  const montar = podeMudar =>
    mount(LigacoesSoNoCelular, {
      props: { podeMudar, inbox: { id: 7 } },
      global: { stubs: { PedirAjudaAEquipe: true } },
    });

  it('quem pode mudar: o custo vem antes do botão de falar com a equipe', () => {
    const wrapper = montar(true);
    expect(wrapper.text()).toContain('HIBRIDO.AVISO_TITULO');
    expect(wrapper.text()).toContain('HIBRIDO.CAMINHO');
    const ajuda = wrapper.findComponent({ name: 'PedirAjudaAEquipe' });
    expect(ajuda.exists()).toBe(true);
    expect(ajuda.props('motivo')).toBe('TODAS_NO_PAINEL');
  });

  it('a frente é uma linha; o porquê e o caminho ficam recolhidos', () => {
    const wrapper = montar(true);
    const recolhido = wrapper.get('details[data-por-que]');
    expect(recolhido.attributes('open')).toBeUndefined();
    expect(recolhido.get('summary').text()).toContain('HIBRIDO.POR_QUE');
    expect(recolhido.text()).toContain('HIBRIDO.AVISO_TEXTO');
  });

  it('quem só vê: diz quem resolve, sem botão', () => {
    const wrapper = montar(false);
    expect(wrapper.text()).toContain('HIBRIDO.CAMINHO_SO_VER');
    expect(wrapper.findComponent({ name: 'PedirAjudaAEquipe' }).exists()).toBe(
      false
    );
  });
});

describe('LigacoesDaCaixaVisual no híbrido (#3748)', () => {
  const montar = props =>
    mount(LigacoesDaCaixaVisual, {
      props: { situacao: 'desligado', liga: true, ...props },
      global: { stubs: { LigacoesSoNoCelular: true, Switch: true } },
    });
  const aviso = w => w.findComponent({ name: 'LigacoesSoNoCelular' });

  it('promete só ligar daqui e mostra o aviso do celular', () => {
    const wrapper = montar({ hibrido: true });
    expect(wrapper.text()).toContain('HIBRIDO.DESLIGADA_LIGA');
    expect(wrapper.text()).not.toContain('CHAVE_TEXTO_LIGA');
    expect(aviso(wrapper).exists()).toBe(true);
  });

  it('ligada: sem a dica de que toca em todos os aparelhos', () => {
    const wrapper = montar({ hibrido: true, ligado: true, situacao: 'ligado' });
    expect(wrapper.text()).toContain('HIBRIDO.LIGADA_LIGA');
    expect(wrapper.text()).not.toContain('DICA_APARELHOS');
  });

  it('desligada: a linha de estado sai da vista, mas o leitor de tela ainda ouve', () => {
    const wrapper = montar({ hibrido: true, disponivel: true });
    const estado = wrapper.get('[data-estado-da-chave]');
    expect(estado.classes()).toContain('sr-only');
    expect(estado.attributes('role')).toBe('status');
    expect(estado.text()).toContain('DESLIGADO');
  });

  it('com erro: sem o aviso do celular', () => {
    const wrapper = montar({ hibrido: true, situacao: 'erro' });
    expect(aviso(wrapper).exists()).toBe(false);
  });

  it('fora do híbrido: a tela de sempre, sem o aviso', () => {
    const wrapper = montar({ hibrido: false });
    expect(wrapper.text()).toContain('CHAVE_TEXTO_LIGA');
    expect(aviso(wrapper).exists()).toBe(false);
  });
});

describe('LigacoesDaCaixaCartao no híbrido (#3748)', () => {
  const montar = props =>
    mount(LigacoesDaCaixaCartao, {
      props: { situacao: 'desligado', hibrido: true, ...props },
      global: {
        stubs: {
          LigacoesSoNoCelular: true,
          PedirAjudaAEquipe: true,
          ChaveDaParte: true,
          BotaoAjustar: true,
        },
      },
    });

  it('pausado: diz que os clientes ainda ligam para o celular', () => {
    const wrapper = montar({ disponivel: false, motivo: 'hibrido_pausado' });
    expect(wrapper.text()).toContain('NOVA.PAUSADO_ESTADO');
    expect(wrapper.text()).toContain('NOVA.ENQUANTO_ISSO');
  });

  it('desconectado: texto simples, sem um segundo quadro nem pedido à equipe', () => {
    const wrapper = montar({
      disponivel: false,
      motivo: 'hibrido_desconectado',
    });
    expect(wrapper.text()).toContain('NOVA.DESCONECTADO_TITULO');
    expect(wrapper.text()).toContain('NOVA.ENQUANTO_ISSO');
    expect(wrapper.findComponent({ name: 'AvisoDaJornada' }).exists()).toBe(
      false
    );
    expect(wrapper.findComponent({ name: 'PedirAjudaAEquipe' }).exists()).toBe(
      false
    );
  });
});
