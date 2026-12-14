<script setup>
import { useI18n } from 'vue-i18n';
import AgenteBotao from '../AgenteBotao.vue';

// #3845 — "Falta para {nome} atender:", quando faltam as duas coisas que a conta resolve para o contratado atender
// ligações: o nome da corretora (primeiro, é da pessoa) e a chave da IA. Uma linha por item, cada uma com quem faz e
// como. Usada na linha "Ligações" da página e no topo da gaveta.
// - corretora: 'escrever' (botão que abre o campo), 'depois' (algo mudou na gaveta: o Salvar leva ao campo) ou
//   'equipe' (quem não cuida dos agentes lê onde fica).
// - chave: 'colocar' (botão, só o administrador), 'depois' (algo mudou na gaveta: o Salvar leva até ela) ou 'equipe'.
// Sem número nos itens: o ícone diz o que é, sem sugerir uma ordem que o botão do rodapé não segue.
defineProps({
  nome: { type: String, required: true },
  corretora: { type: String, default: 'escrever' },
  chave: { type: String, default: 'equipe' },
  // Na página, o primeiro passo (o nome) é o botão cheio: um caminho evidente. Na gaveta, o Salvar já é o principal.
  destaque: { type: Boolean, default: false },
});

const emit = defineEmits(['escrever', 'colocar']);

const { t } = useI18n();
const NS = 'AGENTS.JORNADA.PAGINA.LIGACOES';
</script>

<template>
  <div
    data-falta
    class="flex flex-col gap-3 p-4 text-sm rounded-2xl bg-n-amber-2 ring-1 ring-inset ring-n-amber-6 text-n-slate-12"
  >
    <p class="m-0 font-semibold">{{ t(`${NS}.FALTA.TITULO`, { nome }) }}</p>
    <ul class="flex flex-col gap-3 m-0 p-0 list-none">
      <li data-falta-corretora class="flex items-start gap-3">
        <span
          class="grid rounded-full place-items-center size-6 shrink-0 bg-n-amber-4"
          aria-hidden="true"
        >
          <span class="i-lucide-building-2 size-3.5 text-n-amber-11" />
        </span>
        <div
          class="flex flex-col flex-1 min-w-0 gap-2 sm:flex-row sm:items-start"
        >
          <div class="flex flex-col flex-1 min-w-0 gap-0.5">
            <p class="m-0 font-medium">{{ t(`${NS}.FALTA.CORRETORA`) }}</p>
            <p class="m-0 text-n-slate-11">
              <template v-if="corretora === 'equipe'">
                {{
                  t(`${NS}.SEM_CORRETORA.EQUIPE`, {
                    onde: t('AGENTS.JORNADA.PAGINA.BLOCO_JEITO.TITULO'),
                  })
                }}
              </template>
              <template v-else>
                {{ t(`${NS}.FALTA.CORRETORA_TEXTO`, { nome }) }}
                <template v-if="corretora === 'depois'">
                  {{ t(`${NS}.FALTA.CORRETORA_DEPOIS`) }}
                </template>
              </template>
            </p>
          </div>
          <AgenteBotao
            v-if="corretora === 'escrever'"
            data-falta-escrever
            :variante="destaque ? 'primario' : 'contorno'"
            icone="i-lucide-pencil"
            class="shrink-0 max-sm:w-full"
            :aria-label="t(`${NS}.SEM_CORRETORA.ESCREVER`)"
            @click="emit('escrever')"
          >
            {{ t(`${NS}.FALTA.ESCREVER`) }}
          </AgenteBotao>
        </div>
      </li>
      <li data-falta-chave class="flex items-start gap-3">
        <span
          class="grid rounded-full place-items-center size-6 shrink-0 bg-n-amber-4"
          aria-hidden="true"
        >
          <span class="i-lucide-key-round size-3.5 text-n-amber-11" />
        </span>
        <div
          class="flex flex-col flex-1 min-w-0 gap-2 sm:flex-row sm:items-start"
        >
          <div class="flex flex-col flex-1 min-w-0 gap-0.5">
            <p class="m-0 font-medium">{{ t(`${NS}.FALTA.CHAVE`) }}</p>
            <p class="m-0 text-n-slate-11">
              <template v-if="chave === 'equipe'">
                {{ t(`${NS}.FALTA.CHAVE_EQUIPE`, { nome }) }}
              </template>
              <template v-else>
                {{ t(`${NS}.FALTA.CHAVE_ADMIN`, { nome }) }}
                <template v-if="chave === 'depois'">
                  {{ t(`${NS}.FALTA.CHAVE_DEPOIS`) }}
                </template>
              </template>
            </p>
          </div>
          <AgenteBotao
            v-if="chave === 'colocar'"
            data-falta-colocar
            variante="contorno"
            icone="i-lucide-key-round"
            class="shrink-0 max-sm:w-full"
            :aria-label="t(`${NS}.SEM_CHAVE.COLOCAR`)"
            @click="emit('colocar')"
          >
            {{ t(`${NS}.FALTA.COLOCAR`) }}
          </AgenteBotao>
        </div>
      </li>
    </ul>
    <p class="m-0 text-n-slate-11">{{ t(`${NS}.ATE_LA`) }}</p>
  </div>
</template>
