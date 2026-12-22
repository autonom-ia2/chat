// #4009 — grava a relação e avisa o resto da tela: o selo muda na hora (sem esperar o evento ao vivo) e as outras
// partes que mostram a relação leem de novo. Sem a chave de pessoa próxima, só grava, como antes.
import { useStore } from 'dashboard/composables/store';
import { emitter } from 'shared/helpers/mitt';
import { RELACAO_MUDOU, gravar } from './relacaoDoContato';
import { useProximaLigada } from './useProximaLigada';

// `origem`: quem grava não precisa ouvir o próprio aviso.
export function useGravarRelacao(origem) {
  const store = useStore();
  const proximaLigada = useProximaLigada();

  return async (contactId, relacao, opcoes) => {
    const resposta = await gravar(contactId, relacao, opcoes);
    if (!proximaLigada.value) return resposta;
    const contato = store.getters['contacts/getContact'](contactId);
    if (contato?.id) {
      store.dispatch('contacts/updateContact', {
        ...contato,
        relacao: resposta.relacao,
      });
    }
    emitter.emit(RELACAO_MUDOU, { contactId, origem });
    return resposta;
  };
}
