import { ref } from 'vue';
import { mount } from '@vue/test-utils';
import PaginaHeroi from '../../components/pagina/PaginaHeroi.vue';
import ParadaNoHeroi from '../../components/pagina/ParadaNoHeroi.vue';
import { ESTADO } from '../../utils/estadoDoAgente';

// #3530 — parada pela chave da conta (sem crédito ou chave recusada): no lugar do interruptor do topo, um selo que não
// se aperta. O caminho fica no aviso logo abaixo; a equipe lê no topo quem resolve, pelo nome.
const podeColocarChave = ref(true);
vi.mock('vue-router', () => ({
  useRouter: () => ({ resolve: rota => ({ href: `/app/${rota.name}` }) }),
}));
vi.mock('../../composables/usePermissoesDaJornada', () => ({
  usePermissoesDaJornada: () => ({ podeColocarChave }),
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
  it('sem crédito, no lugar do interruptor fica um selo que não se aperta', () => {
    podeColocarChave.value = true;
    const wrapper = heroi('sem_credito');

    expect(wrapper.find('[role="switch"]').exists()).toBe(false);
    const selo = wrapper.get('[data-selo-da-parada]');
    expect(selo.element.tagName).toBe('P');
    expect(selo.text()).toContain(
      'AGENTS.JORNADA.PAGINA.PARADA.LIGADA_SEM_CREDITO'
    );
  });

  it('sem parada, o interruptor de sempre, que funciona', () => {
    const wrapper = heroi('');
    expect(
      wrapper.get('[role="switch"]').attributes('disabled')
    ).toBeUndefined();
    expect(wrapper.findComponent(ParadaNoHeroi).exists()).toBe(false);
  });
});

describe('ParadaNoHeroi (#3530)', () => {
  it('quem administra vê só o selo: o caminho está no aviso logo abaixo', () => {
    podeColocarChave.value = true;
    const wrapper = mount(ParadaNoHeroi, {
      props: { parada: 'chave_invalida' },
    });

    expect(wrapper.get('[data-selo-da-parada]').text()).toContain(
      'AGENTS.JORNADA.PAGINA.PARADA.LIGADA_CHAVE_INVALIDA'
    );
    expect(wrapper.find('button').exists()).toBe(false);
    expect(wrapper.find('[data-quem-resolve]').exists()).toBe(false);
  });

  it('a equipe lê quem resolve, pelo nome', () => {
    podeColocarChave.value = false;
    const wrapper = mount(ParadaNoHeroi, {
      props: { parada: 'chave_invalida' },
    });
    expect(wrapper.get('[data-quem-resolve]').text()).toContain(
      'AGENTS.JORNADA.PAGINA.PARADA.QUEM_RESOLVE'
    );
  });
});
