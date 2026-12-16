// #3719 PR 4 (decisão 8) — o cartão "Destaque no menu", que vem de um aviso da plataforma (Super Admin › Avisos da
// plataforma, tipo `destaque_no_menu`). Aparece no fim do menu para quem administra uma conta que ainda não tem o
// agente e vê a oferta dele (`autonomia_insurance_oferta`: a flag `cotacao_oferta`, o interruptor da oferta, conta de
// seguros, sem plano). Fechar esconde só para aquela pessoa (`ui_settings`, vale em todo aparelho). Com a oferta
// aceita ("Quero testar grátis"), a conta ganha o plano e o cartão some para todos.
//
// #3912 PR 4: a Prospecção tem o cartão dela, do mesmo jeito: aparece para quem administra a conta que vê a oferta da
// Prospecção (`autonomia_prospecting_oferta`), e o botão leva à página da oferta. Com os dois, o mais novo aparece.
import { ROTA_DA_OFERTA } from 'dashboard/routes/dashboard/autonomia/prospecting/prospeccaoAbre';

export const AGENTE_DE_COTACAO = 'agente_de_cotacao';
export const PROSPECCAO = 'prospeccao';
export const CHAVE_DOS_FECHADOS = 'destaques_no_menu_fechados';

const comOferta = (agente, { conta, cotacaoNoAr }) => {
  if (agente === AGENTE_DE_COTACAO) {
    return cotacaoNoAr && conta?.autonomia_insurance_oferta === true;
  }
  return agente === PROSPECCAO && conta?.autonomia_prospecting_oferta === true;
};

export const destaqueParaMostrar = ({
  destaques,
  conta,
  administrador,
  cotacaoNoAr,
  fechados,
}) => {
  if (!administrador) return null;
  const jaFechados = Array.isArray(fechados) ? fechados : [];
  return (
    (destaques || []).find(
      destaque =>
        comOferta(destaque.agente, { conta, cotacaoNoAr }) &&
        !jaFechados.includes(destaque.id)
    ) || null
  );
};

// -> o nome da rota que o botão do cartão abre: a Cotação (que leva à oferta dela) ou a oferta da Prospecção.
export const rotaDoDestaque = destaque =>
  destaque?.agente === PROSPECCAO ? ROTA_DA_OFERTA : 'autonomia_insurance';

// Os dias grátis do destaque (0 quando a página Preços dos agentes não dá dias): a linha curta do cartão compacto.
export const diasDoDestaque = destaque => Number(destaque?.dias) || 0;

// `{dias}` vira os dias grátis da página Preços dos agentes. Com 0 dias, o texto que fala deles sai e ficam o título e
// o botão: "0 dias grátis" seria promessa errada.
export const textoDoDestaque = destaque => {
  const texto = destaque?.banner_message || '';
  if (!texto.includes('{dias}')) return texto;
  const dias = diasDoDestaque(destaque);
  return dias > 0 ? texto.split('{dias}').join(String(dias)) : '';
};
