<script setup>
import { ref, computed, nextTick } from 'vue';
import { useI18n } from 'vue-i18n';
import { useMapGetter } from 'dashboard/composables/store';
import Button from 'dashboard/components-next/button/Button.vue';
import { frontendURL, conversationUrl } from 'dashboard/helper/URLHelper';

// #3158 (B8b) — os motivos da revisão de conversas, do mais comum ao menos.
// Tocar num motivo abre a lista das conversas dele, cada uma com o link: as 10
// primeiras, e mais 20 a cada toque em "Ver mais" (um motivo pode ter 300).
const props = defineProps({
  revisao: {
    type: Object,
    required: true,
  },
  // A resposta do Guia já apresentou os motivos.
  semTitulo: {
    type: Boolean,
    default: false,
  },
});

const { t } = useI18n();
const accountId = useMapGetter('getCurrentAccountId');
const aberto = ref(null);
const PRIMEIRAS = 10;
const A_MAIS = 20;
const vistas = ref(PRIMEIRAS);

const categorias = computed(() => props.revisao.categorias || []);
const maior = computed(() =>
  Math.max(1, ...categorias.value.map(c => c.conversas.length))
);

// O período e a contagem ficam na linha de situação do cartão (GuideRevisao):
// aqui, só os motivos.
const nome = categoria =>
  categoria.outros
    ? t('AUTONOMIA_GUIDE.REVISAO.MOTIVOS.OUTROS')
    : categoria.nome;

const largura = categoria =>
  `${Math.round((categoria.conversas.length / maior.value) * 100)}%`;

// O motivo aberto é guardado pelo nome, e não pela posição: enquanto lê, a
// ordem muda (do mais comum ao menos) e a lista aberta não pode trocar sozinha.
const chave = categoria => (categoria.outros ? '__outros' : categoria.nome);

const alternar = categoria => {
  aberto.value = aberto.value === chave(categoria) ? null : chave(categoria);
  vistas.value = PRIMEIRAS;
};

// O botão "Fechar a lista" some com a lista: o foco volta ao motivo, para
// quem usa teclado ou leitor de tela não perder o lugar.
const botoes = ref({});
const fechar = async () => {
  const qual = aberto.value;
  aberto.value = null;
  await nextTick();
  botoes.value[qual]?.focus();
};

const verMais = () => {
  vistas.value += A_MAIS;
};

// A lista curta está inteira na tela, e tocar no motivo já a fecha.
const listaLonga = categoria => categoria.conversas.length > PRIMEIRAS;
const aMostrar = categoria => categoria.conversas.slice(0, vistas.value);
const faltamVer = categoria =>
  Math.min(A_MAIS, categoria.conversas.length - vistas.value);

// Pelo nome a pessoa sabe de quem se trata; o número só quando não há nome.
const quemE = conversa =>
  conversa.cliente ||
  t('AUTONOMIA_GUIDE.REVISAO.MOTIVOS.CONVERSA', { numero: conversa.numero });

const linkDaConversa = numero =>
  frontendURL(conversationUrl({ accountId: accountId.value, id: numero }));
</script>

<template>
  <section
    class="flex flex-col gap-2 border-t border-n-weak pt-3"
    :aria-label="t('AUTONOMIA_GUIDE.REVISAO.MOTIVOS.TITULO')"
  >
    <p v-if="!semTitulo" class="mb-0 text-sm font-medium text-n-slate-12">
      {{ t('AUTONOMIA_GUIDE.REVISAO.MOTIVOS.TITULO') }}
    </p>
    <p class="mb-0 text-xs text-n-slate-11">
      {{ t('AUTONOMIA_GUIDE.REVISAO.MOTIVOS.TOQUE') }}
    </p>
    <ul class="reset-base flex flex-col m-0 -mb-2 p-0 list-none">
      <li v-for="(categoria, indice) in categorias" :key="indice">
        <button
          :ref="el => (botoes[chave(categoria)] = el)"
          type="button"
          class="w-[calc(100%+1rem)] min-h-11 -mx-2 px-2 py-2 flex flex-col gap-1 text-left rounded-lg hover:bg-n-alpha-1"
          :aria-expanded="aberto === chave(categoria) ? 'true' : 'false'"
          :aria-controls="`revisao-${revisao.id}-motivo-${indice}`"
          @click="alternar(categoria)"
        >
          <span class="w-full flex items-center gap-2 text-sm text-n-slate-12">
            <span class="flex-1 min-w-0 break-words">{{
              nome(categoria)
            }}</span>
            <span class="font-semibold tabular-nums">
              {{ categoria.conversas.length }}
            </span>
            <span
              class="size-4 shrink-0 text-n-slate-10"
              :class="
                aberto === chave(categoria)
                  ? 'i-lucide-chevron-down'
                  : 'i-lucide-chevron-right'
              "
              aria-hidden="true"
            />
          </span>
          <span class="block w-full h-1.5 rounded-full bg-n-alpha-2">
            <span
              class="block h-1.5 rounded-full bg-n-brand"
              :style="{ width: largura(categoria) }"
            />
          </span>
        </button>
        <ul
          v-if="aberto === chave(categoria)"
          :id="`revisao-${revisao.id}-motivo-${indice}`"
          class="flex flex-col gap-1 m-0 ml-1 mb-3 pl-3 border-l-2 border-n-weak list-none"
        >
          <li
            v-for="conversa in aMostrar(categoria)"
            :key="conversa.numero"
            class="text-sm"
          >
            <router-link
              :to="linkDaConversa(conversa.numero)"
              class="flex flex-col gap-0.5 min-h-11 rounded-lg -mx-2 px-2 py-2 hover:bg-n-alpha-1"
            >
              <span class="min-w-0 text-sm text-n-blue-11 break-words">
                {{ quemE(conversa) }}
              </span>
              <span class="min-w-0 text-n-slate-11 break-words">
                {{ conversa.motivo }}
              </span>
            </router-link>
          </li>
          <li v-if="listaLonga(categoria)" class="flex flex-col gap-2 pt-1">
            <p class="mb-0 text-xs text-n-slate-11 tabular-nums">
              {{
                t(
                  'AUTONOMIA_GUIDE.REVISAO.MOTIVOS.MOSTRANDO',
                  {
                    vistas: aMostrar(categoria).length,
                    count: categoria.conversas.length,
                  },
                  categoria.conversas.length
                )
              }}
            </p>
            <div class="flex flex-wrap gap-2">
              <Button
                v-if="faltamVer(categoria) > 0"
                sm
                slate
                faded
                class="min-h-11"
                :label="
                  t(
                    'AUTONOMIA_GUIDE.REVISAO.MOTIVOS.VER_MAIS',
                    { count: faltamVer(categoria) },
                    faltamVer(categoria)
                  )
                "
                @click="verMais"
              />
              <Button
                sm
                slate
                faded
                class="min-h-11"
                :label="t('AUTONOMIA_GUIDE.REVISAO.MOTIVOS.FECHAR')"
                @click="fechar"
              />
            </div>
          </li>
        </ul>
      </li>
    </ul>
  </section>
</template>
