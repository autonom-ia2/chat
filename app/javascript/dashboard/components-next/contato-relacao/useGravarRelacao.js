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
    const lerContato = () => store.getters['contacts/getContact'](contactId);
    const antes = lerContato()?.relacao_marcada_em;
    const pedir = () => gravar(contactId, relacao, opcoes);
    if (!proximaLigada.value) return pedir();
    // Gravar o mesmo de novo não muda nada: a rede que falhou uma vez se resolve aqui, sem aviso. O que o servidor recusou, não.
    const resposta = await pedir().catch(erro => {
      if (erro?.response?.status < 500) throw erro;
      return pedir();
    });
    const contato = lerContato();
    // O evento ao vivo chegou antes da resposta: o contato já traz a marca mais nova, que pode ser de outra pessoa.
    if (contato?.id && contato.relacao_marcada_em === antes) {
      store.dispatch('contacts/updateContact', {
        ...contato,
        relacao: resposta.relacao,
        relacao_marcada_em: resposta.marcadaEm,
      });
    }
    emitter.emit(RELACAO_MUDOU, { contactId, origem });
    return resposta;
  };
}
