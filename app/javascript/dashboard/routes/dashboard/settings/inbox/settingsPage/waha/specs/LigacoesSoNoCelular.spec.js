import { mount } from '@vue/test-utils';
import LigacoesSoNoCelular from '../LigacoesSoNoCelular.vue';
import LigacoesDaCaixaVisual from '../LigacoesDaCaixaVisual.vue';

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

  it('a frente é uma linha; o porquê e o caminho abrem num toque', async () => {
    const wrapper = montar(true);
    const botao = wrapper.get('[data-por-que]');
    const recolhido = wrapper.get(`#${botao.attributes('aria-controls')}`);
    expect(botao.attributes('aria-expanded')).toBe('false');
    expect(recolhido.element.style.display).toBe('none');
    await botao.trigger('click');
    expect(botao.attributes('aria-expanded')).toBe('true');
    expect(recolhido.element.style.display).toBe('');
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

  it('fora do híbrido: a tela de sempre, sem o aviso', () => {
    const wrapper = montar({ hibrido: false });
    expect(wrapper.text()).toContain('CHAVE_TEXTO_LIGA');
    expect(aviso(wrapper).exists()).toBe(false);
  });
});
