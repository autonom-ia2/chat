// #3669 — quem só pode ver o canal (Settings.vue) lê as partes inteiras, mas não muda nada. Depois de 24 horas e Ligações
// ficam fora do fieldset travado da página (#3791): cada controle de mudar trava ou some sozinho, e o que só lê ou pede
// ajuda (Pedir ajuda à equipe, Ver os últimos 7 dias, Tentar agora) continua funcionando.
import { computed, inject, unref } from 'vue';
import { useI18n } from 'vue-i18n';

export const CANAL_SO_PODE_VER = 'canalSoPodeVer';
// "Ana Souza ou Bruno Lima": os mesmos nomes do aviso do cabeçalho da parte (AvisoSoVer).
export const CANAL_QUEM_MUDA = 'canalQuemMuda';
// O e-mail pronto ao primeiro administrador ({ nome, endereco }), o mesmo "Escrever para…" do aviso do cabeçalho.
export const CANAL_PEDIDO_AO_ADMIN = 'canalPedidoAoAdmin';

export const useSoPodeVerOCanal = () => {
  const valor = inject(CANAL_SO_PODE_VER, false);
  return computed(() => Boolean(unref(valor)));
};

// A quem pedir, pelo nome; sem a lista da equipe, "quem cuida da conta na sua empresa", nunca um nome vazio.
export const useQuemMudaOCanal = () => {
  const { t } = useI18n();
  const valor = inject(CANAL_QUEM_MUDA, '');
  return computed(() => unref(valor) || t('CANAL_24H.SO_VER.QUEM_CUIDA'));
};

export const usePedidoAoAdmin = () => {
  const valor = inject(CANAL_PEDIDO_AO_ADMIN, null);
  return computed(() => unref(valor) || null);
};
