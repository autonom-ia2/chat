import { ref } from 'vue';
import { mount } from '@vue/test-utils';
import PaginaHeroi from '../../components/pagina/PaginaHeroi.vue';
import ParadaNoHeroi from '../../components/pagina/ParadaNoHeroi.vue';
import { ESTADO } from '../../utils/estadoDoAgente';

// #3530 — parada pela chave da conta (sem crédito ou chave recusada): o interruptor do topo fica travado e, ao lado,
// o caminho. Quem administra abre onde se resolve; a equipe lê quem resolve, pelo nome.
const podeColocarChave = ref(true);
const resolverAChave = vi.fn();
vi.mock('vue-router', () => ({
  useRouter: () => ({ resolve: rota => ({ href: `/app/${rota.name}` }) }),
}));
vi.mock('../../composables/usePermissoesDaJornada', () => ({
  usePermissoesDaJornada: () => ({ podeColocarChave }),
}));
vi.mock('../../composables/useLigacoesDoAgente', () => ({
  useCaminhosDasLigacoes: () => ({ resolverAChave }),
}));
vi.mock(
  'dashboard/components-next/conversa-canal/ligacao/useQuemAdministra',
  () => ({ useQuemAdministra: () => ref('Ana Souza') })
);

const heroi = parada =>
  mount(PaginaHeroi, {
    props: {
      nome: 'Bia',
      estado: ESTADO.ATENDENDO,
      hrefLista: '/app/agentes',
      podeGerenciar: true,
      parada,
    },
  });

describe('PaginaHeroi: parada pela chave da conta (#3530)', () => {
  it('sem crédito, o interruptor fica travado e diz por quê', () => {
    podeColocarChave.value = true;
    const wrapper = heroi('sem_credito');
    const interruptor = wrapper.get('[role="switch"]');
    expect(interruptor.attributes('disabled')).toBeDefined();
    expect(wrapper.text()).toContain(
      'AGENTS.JORNADA.PAGINA.PARADA.LIGADA_SEM_CREDITO'
    );
    expect(wrapper.findComponent(ParadaNoHeroi).exists()).toBe(true);
  });

  it('sem parada, o interruptor funciona e não há caminho ao lado', () => {
    const wrapper = heroi('');
    expect(
      wrapper.get('[role="switch"]').attributes('disabled')
    ).toBeUndefined();
    expect(wrapper.findComponent(ParadaNoHeroi).exists()).toBe(false);
  });
});

describe('ParadaNoHeroi (#3530)', () => {
  it('quem administra vê "Ver como pôr crédito" e vai para onde se resolve', async () => {
    podeColocarChave.value = true;
    const wrapper = mount(ParadaNoHeroi, { props: { parada: 'sem_credito' } });
    const botao = wrapper.get('[data-caminho-da-parada]');
    expect(botao.text()).toContain(
      'AGENTS.JORNADA.PAGINA.PARADA.VER_COMO_POR_CREDITO'
    );
    await botao.trigger('click');
    expect(resolverAChave).toHaveBeenCalledWith('sem_credito');
  });

  it('a equipe lê quem resolve, pelo nome', () => {
    podeColocarChave.value = false;
    const wrapper = mount(ParadaNoHeroi, {
      props: { parada: 'chave_invalida' },
    });
    expect(wrapper.find('[data-caminho-da-parada]').exists()).toBe(false);
    expect(wrapper.get('[data-quem-resolve]').text()).toContain(
      'AGENTS.JORNADA.PAGINA.PARADA.QUEM_RESOLVE'
    );
  });
});
