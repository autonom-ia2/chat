import { computed, onMounted } from 'vue';
import { useI18n } from 'vue-i18n';
import { useMapGetter, useStore } from 'dashboard/composables/store';

// #3704 PR 4 (decisão 6) — quem administra a conta, pelo nome, para quem só vê saber a quem mandar o recado. A lista é
// a das pessoas da conta no painel (agents/get); se ainda não veio, é pedida uma vez. Até três nomes ("Ana Souza ou
// Bruno Lima"); sem nome nenhum (a lista não veio), quem chama usa o texto geral.
let pedindo = false;
const MAXIMO = 3;

export function useQuemAdministraAConta() {
  const { locale } = useI18n();
  const store = useStore();
  const pessoas = useMapGetter('agents/getAgents');
  onMounted(() => {
    if (pessoas.value?.length || pedindo) return;
    pedindo = true;
    Promise.resolve(store.dispatch('agents/get'))
      .catch(() => {})
      .finally(() => {
        pedindo = false;
      });
  });

  const lista = computed(() =>
    (pessoas.value || [])
      .filter(pessoa => pessoa.role === 'administrator')
      .map(pessoa => (pessoa.available_name || pessoa.name || '').trim())
      .filter(Boolean)
      .slice(0, MAXIMO)
  );
  // "Ana Souza", "Ana Souza ou Bruno Lima", "Ana, Bruno ou Carla" (no idioma da tela).
  const nomes = computed(() => {
    if (!lista.value.length) return '';
    try {
      return new Intl.ListFormat(locale.value.replace('_', '-'), {
        type: 'disjunction',
      }).format(lista.value);
    } catch (e) {
      return lista.value.join(', ');
    }
  });

  return { nomes, quantos: computed(() => lista.value.length) };
}
