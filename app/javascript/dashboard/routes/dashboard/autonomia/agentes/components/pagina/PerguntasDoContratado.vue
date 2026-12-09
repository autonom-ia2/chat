<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import ContratadosAPI from 'dashboard/api/autonomia/contratados';
import AgenteBotao from '../AgenteBotao.vue';
import AgenteGaveta from '../AgenteGaveta.vue';
import PerguntasEmBlocos from '../criar/PerguntasEmBlocos.vue';
import { useMudancaDasListas } from '../../composables/useMudancaDasListas';
import { contar } from '../../utils/perguntasEmBlocos';
import { erroDoContratado } from '../../utils/contratado';

// #3505 (épico #3504) — "O que {nome} pergunta" na página do agente contratado (Universal, Justos): as perguntas que
// ele faz antes de cotar, escritas por nós e só do que a cotação do fornecedor aceita (`Contratados::Perguntas`). Na
// gaveta, a PerguntasEmBlocos em modo de catálogo (#3514): as obrigatórias ficam sempre ligadas, com cadeado, e a
// corretora liga ou desliga as outras; não há "Suas perguntas".
// A lista vem no próprio agente (`contratado.perguntas`, o contrato do catálogo: { id, texto, bloco, fixa, tirada });
// sem ela (modelo sem catálogo), o bloco não aparece. Cada toque grava na hora (como na página do agente pronto por
// ramo, RamoNaPagina): sai a lista dos ids ligados, com os três nomes como estão (o servidor confere os três juntos),
// e a página relê o agente (`atualizado`). Vale na mensagem seguinte do cliente.
// `podeMudar` falso (quem só vê): a gaveta abre só para ler.
const props = defineProps({
  agente: { type: Object, required: true },
  nome: { type: String, required: true },
  podeMudar: { type: Boolean, default: false },
});

const emit = defineEmits(['atualizado']);

const { t } = useI18n();
const NS = 'AGENTS.CONTRATADOS.PERGUNTAS';

const dados = computed(() => props.agente.contratado || {});
// A lista que a tela mostra: a do servidor, trocada pela que ele acabou de aceitar até o agente relido chegar.
const itens = ref(dados.value.perguntas || null);
watch(
  () => dados.value.perguntas,
  novas => {
    itens.value = novas || null;
  }
);
const ligadas = computed(() => (itens.value ? contar(itens.value).ligadas : 0));

const idsLigados = lista =>
  lista.filter(item => !item.fixa && !item.tirada).map(item => item.id);

const aberta = ref(false);

const { gravando, mudar } = useMudancaDasListas({
  gravar: async ({ perguntas: lista }) => {
    await ContratadosAPI.salvarDados(props.agente.id, {
      nomeAgente: dados.value.nome_agente || '',
      nomeCorretora: dados.value.nome_corretora || '',
      sobreCorretora: dados.value.sobre_corretora || '',
      perguntas: idsLigados(lista),
    });
    itens.value = lista;
    emit('atualizado');
  },
  pode: () => Boolean(itens.value),
  aoFalhar: erro => {
    const { code, texto } = erroDoContratado(t, erro);
    // A lista do servidor mudou (outro modelo de catálogo): relê o agente, e a gaveta mostra a lista nova.
    if (code === 'perguntas') emit('atualizado');
    // Sem código (rede, 5xx): o texto desta tela, que diz onde tocar de novo; com a gaveta aberta ou fechada.
    if (code) useAlert(texto);
    else if (aberta.value) useAlert(t(`${NS}.ERRO_ABERTA`));
    else useAlert(t(`${NS}.ERRO_FECHADA`, { nome: props.nome }));
  },
});

// A gaveta guarda o toque feito enquanto o anterior ainda grava (`pendente`): fechar nessa hora perderia o toque. Ela
// espera ele sair e fecha sozinha (o mesmo da ProntoDoRamo).
const blocos = ref(null);
const querFechar = ref(false);
const podeFechar = () => {
  if (!blocos.value?.pendente) return true;
  querFechar.value = true;
  return false;
};
const fechar = () => {
  querFechar.value = false;
  aberta.value = false;
};
watch(
  () => blocos.value?.pendente,
  pendente => {
    if (!pendente && querFechar.value) fechar();
  }
);
</script>

<template>
  <section
    v-if="itens"
    data-perguntas-do-contratado
    aria-labelledby="perguntas-do-contratado-titulo"
    class="flex flex-col gap-1 p-5 shadow-sm rounded-2xl bg-n-solid-1 ring-1 ring-inset ring-n-weak dark:ring-n-slate-6"
  >
    <h2
      id="perguntas-do-contratado-titulo"
      class="m-0 text-lg font-semibold text-n-slate-12"
    >
      {{ t(`${NS}.TITULO`, { nome }) }}
    </h2>
    <p class="m-0 text-sm text-n-slate-11">
      {{
        podeMudar
          ? t(`${NS}.NOTA_MUDA`, { nome })
          : t(`${NS}.NOTA_VE`, { nome })
      }}
    </p>
    <div
      class="flex flex-col items-stretch gap-3 pt-3 sm:flex-row sm:items-center"
    >
      <span class="flex items-center flex-1 min-w-0 gap-3">
        <span
          class="i-lucide-list-checks size-5 shrink-0 text-n-slate-11"
          aria-hidden="true"
        />
        <span data-quantas class="text-base text-n-slate-12">
          {{ t(`${NS}.QUANTAS`, { n: ligadas }, ligadas) }}
        </span>
      </span>
      <AgenteBotao
        data-abrir-perguntas
        class="max-sm:w-full max-sm:ring-1 max-sm:ring-inset max-sm:ring-n-blue-9 shrink-0"
        variante="fantasma"
        :aria-label="
          podeMudar
            ? t(`${NS}.ALTERAR_ARIA`, { nome })
            : t(`${NS}.VER_ARIA`, { nome })
        "
        @click="aberta = true"
      >
        {{ podeMudar ? t(`${NS}.ALTERAR`) : t(`${NS}.VER`) }}
      </AgenteBotao>
    </div>

    <AgenteGaveta
      v-if="aberta"
      :titulo="t(`${NS}.TITULO`, { nome })"
      :pode-fechar="podeFechar"
      guarda-no-x
      @fechar="fechar"
    >
      <div class="flex flex-col gap-4">
        <p class="m-0 text-sm leading-relaxed text-n-slate-11">
          {{
            podeMudar
              ? t(`${NS}.GAVETA_MUDA`, { nome })
              : t(`${NS}.GAVETA_VE`, { nome })
          }}
        </p>
        <PerguntasEmBlocos
          ref="blocos"
          catalogo
          :itens="itens"
          :nome="nome"
          :pode-mudar="podeMudar"
          :gravando="gravando.perguntas === true"
          @mudar="(lista, aoGravar) => mudar('perguntas', lista, aoGravar)"
        />
      </div>
    </AgenteGaveta>
  </section>
</template>
