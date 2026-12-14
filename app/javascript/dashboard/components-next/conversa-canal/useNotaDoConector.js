// A última mensagem na lista de conversas é a nota técnica antiga do conector WAHA?
// (#1941, item 2; #3464). Devolve a chave do aviso curto que a prévia mostra no lugar
// do texto técnico, ou null.
import { computed, toValue } from 'vue';
import { useMapGetter } from 'dashboard/composables/store';
import { avisoDaNotaDoConector } from './notaDoConector';

export const useNotaDoConector = mensagem => {
  const caixaPorId = useMapGetter('inboxes/getInbox');

  return computed(() => {
    const atual = toValue(mensagem);
    return avisoDaNotaDoConector({
      caixa: caixaPorId.value(atual?.inbox_id),
      privada: atual?.private,
      conteudo: atual?.content,
    });
  });
};
