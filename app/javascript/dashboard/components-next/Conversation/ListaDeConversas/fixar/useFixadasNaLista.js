// #3363 — as conversas fixadas na lista: quem está fixado, pôr na frente e trocar.
// A ordem é a do servidor (Conversations::SortService): as fixadas primeiro e, dentro de cada grupo, a ordenação da
// lista. Para quem não fixou nada, a lista volta igual.
import { computed, onMounted, provide, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useEmitter } from 'dashboard/composables/emitter';
import { useMapGetter, useStore } from 'dashboard/composables/store';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import { useListaNova } from '../useListaNova';

export const CHAVE_DAS_FIXADAS = 'fixadasNaLista';

export const fixadasNaFrente = (conversas, fixadas) =>
  fixadas.size
    ? [
        ...conversas.filter(({ id }) => fixadas.has(id)),
        ...conversas.filter(({ id }) => !fixadas.has(id)),
      ]
    : conversas;

// recomecarPaginas: pede a lista de novo a partir da página 1, sem esvaziar a tela.
export function useFixadasNaLista({ recomecarPaginas }) {
  const { t } = useI18n();
  const store = useStore();
  const ids = useMapGetter('conversasFixadas/getIds');
  const conversaPorId = useMapGetter('getConversationById');
  // Só na lista nova: a antiga não tem alfinete nem como desafixar.
  const listaNova = useListaNova();
  const fixadas = computed(() => new Set((listaNova.value && ids.value) || []));

  const ler = () => store.dispatch('conversasFixadas/ler');
  onMounted(ler);
  useEmitter(BUS_EVENTS.WEBSOCKET_RECONNECT_COMPLETED, ler);

  // A próxima página conta a partir da ordem do servidor. Desafixar puxa as outras para cima, e a próxima página pularia
  // conversa. Fixar em outra tela, ou pela busca, põe no topo uma conversa que esta lista ainda não tem. Nos dois casos
  // as páginas recomeçam: o que já está na tela não se repete (a loja junta por id). Fixar uma que já está aqui não muda
  // o que falta.
  watch(ids, (agora, antes) => {
    if (!agora || !antes) return;
    const saiu = antes.some(id => !agora.includes(id));
    const entrouSemEstarNaLista = agora.some(
      id => !antes.includes(id) && !conversaPorId.value(id)
    );
    if (saiu || entrouSemEstarNaLista) recomecarPaginas();
  });

  const trocar = async id => {
    const fixada = fixadas.value.has(id);
    try {
      await store.dispatch(
        `conversasFixadas/${fixada ? 'desafixar' : 'fixar'}`,
        id
      );
      useAlert(
        t(`LISTA_DE_CONVERSAS.FIXAR.${fixada ? 'DESAFIXADA' : 'FIXADA'}`)
      );
    } catch {
      useAlert(
        t(
          `LISTA_DE_CONVERSAS.FIXAR.${fixada ? 'ERRO_AO_DESAFIXAR' : 'ERRO_AO_FIXAR'}`
        )
      );
    }
  };

  provide(CHAVE_DAS_FIXADAS, { fixadas, trocar });

  return { fixadas };
}
