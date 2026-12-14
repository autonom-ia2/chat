<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useCanManage } from 'dashboard/composables/useCanManage';
import { useAlertasDaConexao } from './useAlertasDaConexao';

// #3703 PR 4 — um produto em "O que a corretora tem no Aggilizador": só os que o agente cota (ou todos, sem agente;
// o resto vira uma linha no CorpoDaConexao). Diz quantas seguradoras cotam, quem não aceitou o acesso da corretora e o que conferir quando nenhuma cota.
const props = defineProps({
  produto: { type: Object, required: true },
  rotulo: { type: String, required: true },
  // #3703 PR 2 — com a senha recusada a lista está parada: o problema é a senha, e o cartão não pede para mexer nas
  // seguradoras nem para tocar num "Conferir agora" que não aparece.
  parado: { type: Boolean, default: false },
});

const { t } = useI18n();
const NS = 'INSURANCE.CONEXAO_NOVA';
const canManage = useCanManage('insurance_manage');
const { recusadasDo, cotamDe, alertaDo, recusaNoTopo } = useAlertasDaConexao();

const alerta = computed(() => (props.parado ? null : alertaDo(props.produto)));
const recusadas = computed(() =>
  recusadasDo(props.produto).map(seg => seg.nome)
);
const emLista = nomes =>
  nomes.length < 2
    ? nomes.join('')
    : t(`${NS}.PRODUTOS.LISTA`, {
        primeiros: nomes.slice(0, -1).join(', '),
        ultimo: nomes[nomes.length - 1],
      });

// Quem recusou vem antes do "sem seguradora": todas recusando, o problema é a senha, não liberar.
const selo = computed(() => {
  if (!recusadas.value.length) {
    return t(`${NS}.ALERTA.PRODUTO.SEM_SEGURADORA`);
  }
  return recusadas.value.length === 1
    ? t(`${NS}.ALERTA.PRODUTO.SEM_UMA`, { seguradora: recusadas.value[0] })
    : t(`${NS}.ALERTA.PRODUTO.SEM_VARIAS`, { n: recusadas.value.length });
});

// "8 seguradoras", "10 de 12 seguradoras cotam" quando alguma está fora, ou "nenhuma cota".
const contagem = computed(() => {
  const { seguradoras } = props.produto;
  // Lista parada pela senha: só o que a corretora tem, sem dizer quantas cotam (o topo diz que parou).
  if (props.parado) {
    return t(`${NS}.PRODUTOS.SEGURADORAS`, { n: seguradoras }, seguradoras);
  }
  const cotam = cotamDe(props.produto);
  if (cotam > 0 && cotam < seguradoras) {
    return t(
      `${NS}.ALERTA.PRODUTO.COTAM_DE`,
      { n: cotam, total: seguradoras },
      cotam
    );
  }
  if (cotam === 0) return t(`${NS}.ALERTA.PRODUTO.NENHUMA_COTA`);
  return t(`${NS}.PRODUTOS.SEGURADORAS`, { n: seguradoras }, seguradoras);
});
</script>

<template>
  <li
    data-produto
    :data-alerta="alerta || undefined"
    class="flex flex-col gap-1 p-4 rounded-xl ring-1 ring-inset bg-n-solid-1"
    :class="alerta ? 'ring-n-amber-6' : 'ring-n-weak dark:ring-n-slate-6'"
  >
    <div class="flex flex-wrap items-center justify-between gap-2">
      <span class="text-base font-semibold text-n-slate-12">
        {{ rotulo }}
      </span>
      <span
        v-if="alerta"
        data-selo-alerta
        class="px-2 py-0.5 text-xs font-medium rounded-full bg-n-amber-3 text-n-amber-11"
      >
        {{ selo }}
      </span>
    </div>
    <span class="text-sm text-n-slate-11">{{ contagem }}</span>
    <span
      v-if="alerta && recusadas.length && !recusaNoTopo"
      data-recusou-no-produto
      class="text-sm text-n-slate-12"
    >
      {{
        t(
          `${NS}.ALERTA.PRODUTO.RECUSOU`,
          { nomes: emLista(recusadas) },
          recusadas.length
        )
      }}
    </span>
    <span
      v-else-if="alerta === 'sem_seguradora' && !recusadas.length"
      data-conferir-seguradoras
      class="text-sm text-n-slate-12"
    >
      {{
        t(
          canManage
            ? `${NS}.ALERTA.PRODUTO.CONFERIR`
            : `${NS}.ALERTA.PRODUTO.CONFERIR_SO_VE`,
          { produto: rotulo }
        )
      }}
    </span>
  </li>
</template>
