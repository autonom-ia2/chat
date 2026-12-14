import { computed } from 'vue';
import { useMapGetter } from 'dashboard/composables/store';
import {
  getUserPermissions,
  hasPermissions,
} from 'dashboard/helper/permissionsHelper';
import {
  CRM_MANAGE_AI_PERMISSION,
  INSURANCE_PERMISSIONS,
  SCHEDULING_PERMISSIONS,
} from 'dashboard/constants/permissions';

// #1181 (DECISOES.md item 8) — links para telas de fora do módulo só aparecem para quem pode
// abri-las. As listas repetem o `meta.permissions` das rotas de destino:
// settings_inbox_new (inbox.routes.js) e crm_handoff_settings_index (assignmentPolicy.routes.js,
// que também exige CRM e IA do CRM ligados na instalação) e settings_booking (booking.routes.js,
// Páginas de agendamento: mora no CRM, então exige o CRM ligado na instalação) e autonomia_insurance_agent
// (autonomia.routes.js, a Cotação: #3504, o link "Ver a cotação" da página da Lia).
const CONECTAR_CANAL = ['administrator', 'inbox_manage'];
const QUEM_RECEBE = ['administrator', CRM_MANAGE_AI_PERMISSION];
const AGENDAMENTO = ['administrator', ...SCHEDULING_PERMISSIONS];
const COTACAO = ['administrator', ...INSURANCE_PERMISSIONS];
// #3530 — a chave da OpenAI da conta é credencial colada de outro sistema: só o administrador coloca (CLAUDE.md,
// funções personalizadas), mesmo que a rota da integração aceite integration_manage.
const COLOCAR_CHAVE = ['administrator'];

const crmComIaLigado = () =>
  window.globalConfig?.CRM_KANBAN_ENABLED === 'true' &&
  window.globalConfig?.CRM_AI_ENABLED === 'true';

export function usePermissoesDaJornada() {
  const usuario = useMapGetter('getCurrentUser');
  const contaId = useMapGetter('getCurrentAccountId');

  const permissoes = computed(() =>
    getUserPermissions(usuario.value, contaId.value)
  );

  const podeConectarCanal = computed(() =>
    hasPermissions(CONECTAR_CANAL, permissoes.value)
  );
  const podeEscolherQuemRecebe = computed(
    () => crmComIaLigado() && hasPermissions(QUEM_RECEBE, permissoes.value)
  );

  const podeAbrirAgendamento = computed(
    () =>
      window.globalConfig?.CRM_KANBAN_ENABLED === 'true' &&
      hasPermissions(AGENDAMENTO, permissoes.value)
  );

  const podeAbrirCotacao = computed(() =>
    hasPermissions(COTACAO, permissoes.value)
  );

  const podeColocarChave = computed(() =>
    hasPermissions(COLOCAR_CHAVE, permissoes.value)
  );

  // Sem CRM e IA do CRM na instalação, a tela de Atribuição não existe: quem usa esconde o "Peça a
  // um administrador", que só faz sentido quando falta permissão.
  const crmLigado = computed(() => crmComIaLigado());

  return {
    podeConectarCanal,
    podeEscolherQuemRecebe,
    podeAbrirAgendamento,
    podeAbrirCotacao,
    podeColocarChave,
    crmLigado,
  };
}
