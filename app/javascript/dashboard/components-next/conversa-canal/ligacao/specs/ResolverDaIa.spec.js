import { ref } from 'vue';
import { mount } from '@vue/test-utils';
import ResolverDaIa from '../ResolverDaIa.vue';

// #3530: na ligação que a agente de IA não pôde atender, quem administra tem o caminho; a equipe lê a quem pedir.
const podeColocarChave = ref(true);
const resolverAChave = vi.fn();
vi.mock(
  'dashboard/routes/dashboard/autonomia/agentes/composables/usePermissoesDaJornada',
  () => ({ usePermissoesDaJornada: () => ({ podeColocarChave }) })
);
vi.mock(
  'dashboard/routes/dashboard/autonomia/agentes/composables/useLigacoesDoAgente',
  () => ({ useCaminhosDasLigacoes: () => ({ resolverAChave }) })
);

describe('ResolverDaIa', () => {
  it('quem administra tem o botão que resolve', async () => {
    podeColocarChave.value = true;
    const wrapper = mount(ResolverDaIa, { props: { motivo: 'sem_credito' } });

    await wrapper.get('[data-resolver-da-ia]').trigger('click');
    expect(resolverAChave).toHaveBeenCalledWith('sem_credito');
    expect(wrapper.find('[data-avise-o-admin]').exists()).toBe(false);
  });

  it('a equipe não fica sem caminho: lê a quem pedir', () => {
    podeColocarChave.value = false;
    const wrapper = mount(ResolverDaIa, { props: { motivo: 'sem_credito' } });

    expect(wrapper.find('[data-resolver-da-ia]').exists()).toBe(false);
    expect(wrapper.find('[data-avise-o-admin]').exists()).toBe(true);
  });
});
