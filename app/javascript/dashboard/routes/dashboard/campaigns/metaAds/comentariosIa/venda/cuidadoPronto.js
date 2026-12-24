import { privadoLongoDemais } from 'dashboard/helper/privadoDoInstagram';
import { CONVITE, DIRETO, longoParaBotao } from '../caminhoDoPrivado';
import { NO_COMENTARIO, NO_PRIVADO, podeSeguir } from '../quemResponde';

// Vender na conversa (#4010): a tela de um campo só liga o cuidado com o que os passos do assistente (CuidarDono) já trazem marcado. Aqui
// ficam esses padrões, no mesmo formato que os passos entregam, para quem não abre "Mudar a primeira mensagem".
export const cuidadoPronto = (data, t, { mensagem, vendendo }) => {
  const KEY = 'META_ADS_COMMENTS_AI';
  const liberados =
    data.private_available === false
      ? [NO_COMENTARIO]
      : [NO_COMENTARIO, NO_PRIVADO];
  // Sem ninguém para responder nos comentários, a mensagem dela ainda sai no privado. Começando a vender, a atendente entra junto.
  const modes =
    vendendo || podeSeguir(data.responders || [], true)
      ? liberados
      : liberados.filter(modo => modo === NO_PRIVADO);
  const convite = t(`${KEY}.ENTREGA.INVITE_DEFAULT`);
  const junto = `${mensagem}\n\n${convite}`;
  const cabeOConvite = !privadoLongoDemais(junto) && !longoParaBotao(junto);
  const comConvite = Boolean(data.follow_available) && cabeOConvite;
  return {
    message: mensagem,
    paraQuem: t(`${KEY}.DONO.WHO.DEFAULT`),
    phrase: data.phrases?.[0] || t(`${KEY}.DONO.SEE.PHRASE_DEFAULT`),
    escrita: data.writes ? { temas: ['offer'] } : undefined,
    quem: { modes, agent_id: null },
    entrega: {
      delivery: comConvite ? CONVITE : DIRETO,
      ...(comConvite && { invite_text: convite }),
      button: null,
    },
  };
};

// O que os passos guardaram e ainda não foi para o servidor, no formato do Painel: reabrir mostra como ficou.
export const comoPainel = (data, cuidado) => {
  if (!cuidado) return data;
  const { quem, entrega, escrita } = cuidado;
  return {
    ...data,
    message: cuidado.message,
    para_quem: cuidado.paraQuem,
    phrases: cuidado.phrase ? [cuidado.phrase] : data.phrases,
    modes: quem.modes,
    responders: (data.responders || []).map(rede => ({
      ...rede,
      escolhido: rede.agente?.id === quem.agent_id,
    })),
    ...(escrita && {
      temas: escrita.temas,
      assunto_proibido: escrita.assuntoProibido || '',
      tom: escrita.tom || '',
    }),
    ...(entrega && {
      delivery: entrega.delivery,
      invite_text: entrega.invite_text,
      path_texts: entrega.path_texts,
      button: entrega.button,
      file: cuidado.arquivo || null,
    }),
  };
};
