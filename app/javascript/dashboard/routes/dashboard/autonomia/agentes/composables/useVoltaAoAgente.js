import { useI18n } from 'vue-i18n';
import { useRoute } from 'vue-router';
import { FALTA } from '../utils/seguroDoCliente';
import { DO_AGENTE, lerVolta } from '../utils/voltaAoAgente';

// #4066 — no fim de trazer os seguros e de conectar um canal: `{ rotulo, conectou, rota }` do agente de onde a pessoa veio
// por este `passo`, ou null (os botões de sempre). A página do agente abre na opção (`?opcao=seguro`).
export function useVoltaAoAgente(passo) {
  const { t } = useI18n();
  const conta = useRoute()?.params?.accountId;
  const volta = conta ? lerVolta({ conta, passo }) : null;
  if (!volta) return null;
  return {
    rotulo: t('AGENTS.JORNADA.SEGURO_DO_CLIENTE.VOLTAR', { nome: volta.nome }),
    conectou: t('AGENTS.JORNADA.SEGURO_DO_CLIENTE.CONECTOU', {
      nome: volta.nome,
    }),
    rota: {
      name: 'autonomia_agent_panel',
      params: { accountId: conta, agentId: volta.id },
      query: { opcao: 'seguro' },
    },
  };
}

// #4147 — o login do Instagram, do Google e da Microsoft sai do painel e volta num endereço que quem monta é o servidor, sem
// a marca do agente, também quando a pessoa cancela. Esta é a tela em que o painel abriu, e não por um F5?
const abriuNestaTela = rota => {
  const [entrada] = window.performance?.getEntriesByType?.('navigation') || [];
  if (entrada?.type !== 'navigate' || !rota?.path) return false;
  const semBarra = caminho =>
    caminho.endsWith('/') ? caminho.slice(0, -1) : caminho;
  return semBarra(new URL(entrada.name).pathname) === semBarra(rota.path);
};

// #4147 — a mesma volta, só para quem chegou à tela pelo botão do agente (DO_AGENTE no endereço) ou voltou a ela do login.
export function useVoltaDeQuemVeioDoAgente() {
  const rota = useRoute();
  const veio = rota?.query?.de === DO_AGENTE.de || abriuNestaTela(rota);
  const volta = useVoltaAoAgente(FALTA.CONECTAR);
  return veio ? volta : null;
}
