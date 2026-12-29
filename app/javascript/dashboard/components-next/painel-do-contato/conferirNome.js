// #4260 — a conferência do nome com o WhatsApp começa quando a conversa abre (o topo), e o painel usa a mesma resposta: o
// cartão "Usar este nome" já entra pronto, em vez de aparecer debaixo do dedo. Guarda só a última, por pouco tempo, e só
// enquanto o nome for o de quando perguntou; depois da resposta, só o que voltou nela: o de antes quer dizer que alguém desfez.
import ContactAPI from 'dashboard/api/contacts';

const VALE_POR = 60 * 1000;
let ultima = null;

// Alguém mexeu no nome: a resposta que ainda vier é de antes disso.
export const esquecerConferencia = () => {
  ultima = null;
};

export const aindaVale = pedido => ultima?.pedido === pedido;

export const conferirNome = ({ id, name }, conversaId) => {
  const chave = `${id}:${conversaId}`;
  if (
    ultima?.chave === chave &&
    ultima.nomes.includes(name) &&
    Date.now() - ultima.em < VALE_POR
  ) {
    return ultima.pedido;
  }

  const esta = { chave, em: Date.now(), nomes: [name] };
  esta.pedido = ContactAPI.nomeNoWhatsapp(id, conversaId).then(
    resposta => {
      esta.nomes = [resposta.data.payload.name];
      return resposta;
    },
    falha => {
      if (ultima === esta) ultima = null;
      throw falha;
    }
  );
  ultima = esta;
  return esta.pedido;
};
