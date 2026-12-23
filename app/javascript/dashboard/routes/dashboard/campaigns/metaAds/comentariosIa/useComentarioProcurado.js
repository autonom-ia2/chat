import { ref } from 'vue';

// Cuidar dos comentários (#4039): quem toca em "Responder no post" cai já no comentário da pessoa. A lista do post e a do anúncio
// vêm aos poucos, então a página procura sozinha, uma página por vez, até PAGINAS. Só diz que o comentário sumiu depois de ler tudo.
// Enquanto há fase, a página mostra só esse comentário: quem veio responder uma pessoa não se perde na lista. "Ver todos os comentários"
// encerra a procura, e a página volta inteira.
export const PAGINAS = 5;

// lista() -> [{ id }]; temMais() -> há outra página na Meta; lerMais() -> lê a próxima, e devolve false se a Meta falhou.
export const useComentarioProcurado = ({ lista, temMais, lerMais }) => {
  // '' (nada a procurar), 'procurando', 'achou', 'parou' (antes do fim), 'falhou' (a Meta não respondeu) ou 'sumiu' (leu tudo).
  const fase = ref('');
  let procura = 0;

  const procurar = async id => {
    procura += 1;
    const minha = procura;
    const achou = () => lista().some(comentario => comentario.id === id);
    if (!id) {
      fase.value = '';
      return;
    }
    fase.value = 'procurando';
    let leu = true;
    for (let lidas = 0; lidas < PAGINAS && !achou() && temMais(); lidas += 1) {
      // Uma página depende do cursor da anterior.
      // eslint-disable-next-line no-await-in-loop
      leu = await lerMais();
      if (minha !== procura) return;
      if (leu === false) {
        // A Meta costuma responder na segunda vez: só então a pessoa lê que falhou.
        // eslint-disable-next-line no-await-in-loop
        leu = await lerMais();
        if (minha !== procura) return;
      }
      if (leu === false) break;
    }
    if (achou()) fase.value = 'achou';
    else if (leu === false) fase.value = 'falhou';
    else fase.value = temMais() ? 'parou' : 'sumiu';
  };

  // A primeira leitura da lista é da página: é ela quem diz que está lendo de novo ('procurando') ou que a leitura falhou ('falhou').
  const marcar = valor => {
    procura += 1;
    fase.value = valor;
  };

  return { fase, procurar, marcar };
};
