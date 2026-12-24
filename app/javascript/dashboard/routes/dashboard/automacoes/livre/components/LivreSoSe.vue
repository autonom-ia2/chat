<script setup>
import { computed, ref, useId, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import ChoiceSelect from 'dashboard/components-next/choice-select/ChoiceSelect.vue';
import LivreResumoDasCondicoes from './LivreResumoDasCondicoes.vue';
import { fraseDaCondicao } from '../frases';
import {
  MODOS,
  contar,
  filhasDe,
  grupoEditavel,
  modoDe,
  raiz,
} from '../condicoes';

// #3482 — o "Só se": as condições do gatilho e como elas se juntam. Em cima,
// "Passa quando: todas são verdade / pelo menos uma é verdade"; "Pôr um grupo"
// abre uma caixa com a mesma escolha dentro (um nível só). Sem caixinha de "e"
// ou "ou" entre as linhas: misturar sem grupo deixaria a ordem em dúvida. A
// frase de resumo, embaixo, diz o que vai rodar.
const props = defineProps({
  filtros: { type: Array, default: () => [] },
  catalogo: { type: Object, required: true },
  podeMudar: { type: Boolean, default: false },
  soLeitura: { type: Boolean, default: false },
});
const emit = defineEmits(['alterar', 'modo', 'tirarGrupo']);

const { t } = useI18n();
const P = 'AUTOMACAO_LIVRE.E_OU';
const idTopo = useId();
const idGrupo = useId();
// Tirar um grupo some com várias linhas de uma vez: pergunta antes, ali mesmo.
const confirmando = ref(null);
watch(
  () => props.filtros,
  () => {
    confirmando.value = null;
  }
);
const tirar = indice => {
  confirmando.value = null;
  emit('tirarGrupo', indice);
};

const topo = computed(() => raiz(props.filtros));
const total = computed(() => contar(props.filtros));
const modos = computed(() =>
  MODOS.map(valor => ({
    value: valor,
    label: t(`${P}.${valor.toUpperCase()}`),
  }))
);
const frase = condicao => fraseDaCondicao(condicao, props.catalogo, t);
// O "e"/"ou" do topo só faz sentido com duas linhas ou mais.
const escolheOTopo = computed(() => topo.value.itens.length > 1);
// Um grupo de uma linha só vale como essa linha: a tela diz como seguir.
const grupos = computed(() => topo.value.itens.some(grupoEditavel));
// Quem só lê vê as condições numa frase só; as linhas existem para mudar cada uma.
const soFrase = computed(() => props.soLeitura && total.value > 1);
const umaLinha = grupo => filhasDe(grupo).length === 1;
const modoDoGrupo = grupo => modoDe(grupo);
</script>

<template>
  <div class="flex flex-col gap-2" data-so-se>
    <p v-if="!total" class="mb-0 text-[0.9375rem] text-n-slate-11">
      {{ $t('AUTOMACAO_LIVRE.CONFIRA.SEM_CONDICAO') }}
    </p>

    <div
      v-if="escolheOTopo && !soFrase"
      class="flex flex-col gap-1.5"
      data-modo-do-topo
    >
      <label
        :for="podeMudar ? idTopo : undefined"
        class="text-sm text-n-slate-11"
      >
        {{ $t(`${P}.PASSA_QUANDO`) }}
      </label>
      <ChoiceSelect
        v-if="podeMudar"
        :model-value="topo.modo"
        :trigger-id="idTopo"
        :aria-label="$t(`${P}.PASSA_QUANDO`)"
        :options="modos"
        @update:model-value="novo => emit('modo', { onde: 'topo', modo: novo })"
      />
      <p v-else class="mb-0 text-base text-n-slate-12">
        {{ modos.find(item => item.value === topo.modo)?.label }}
      </p>
    </div>

    <LivreResumoDasCondicoes
      v-if="total > 1"
      :filtros="filtros"
      :catalogo="catalogo"
      :rotulo="!soLeitura"
    />

    <template v-for="(item, indice) in soFrase ? [] : topo.itens" :key="indice">
      <div
        v-if="grupoEditavel(item)"
        data-grupo
        class="flex flex-col gap-3 p-3 border border-dashed md:p-4 rounded-2xl border-n-strong bg-n-alpha-1"
      >
        <div class="flex flex-col gap-1.5">
          <span class="text-sm font-semibold text-n-slate-11">
            {{ $t(`${P}.GRUPO`) }}
          </span>
          <template v-if="!umaLinha(item)">
            <label
              :for="podeMudar ? `${idGrupo}-${indice}` : undefined"
              class="text-sm text-n-slate-11"
            >
              {{ $t(`${P}.GRUPO_PASSA_QUANDO`) }}
            </label>
            <ChoiceSelect
              v-if="podeMudar"
              data-modo-do-grupo
              :model-value="modoDoGrupo(item)"
              :trigger-id="`${idGrupo}-${indice}`"
              :aria-label="$t(`${P}.GRUPO_PASSA_QUANDO`)"
              :options="modos"
              @update:model-value="
                novo => emit('modo', { onde: indice, modo: novo })
              "
            />
            <p v-else class="mb-0 text-base text-n-slate-12">
              {{
                modos.find(opcao => opcao.value === modoDoGrupo(item))?.label
              }}
            </p>
          </template>
        </div>
        <div
          v-for="(filha, posicao) in filhasDe(item)"
          :key="posicao"
          data-filtro
          class="flex items-center gap-3 p-3 border md:p-4 rounded-2xl border-n-weak bg-n-solid-1"
        >
          <p class="flex-1 mb-0 text-base text-n-slate-12">
            {{ frase(filha) }}
          </p>
          <Button
            v-if="podeMudar"
            :label="$t('AUTOMACAO_LIVRE.ALTERAR')"
            slate
            faded
            size="sm"
            class="min-h-11 shrink-0"
            @click="emit('alterar', `condicao@${indice}.${posicao}`)"
          />
        </div>
        <p
          v-if="podeMudar && umaLinha(item)"
          data-grupo-uma-linha
          role="status"
          class="px-4 py-3 mb-0 text-sm rounded-xl bg-n-alpha-2 text-n-slate-12"
        >
          {{ $t(`${P}.GRUPO_UMA_LINHA`) }}
        </p>
        <div v-if="podeMudar" class="flex flex-wrap items-center gap-x-5">
          <Button
            data-adicionar-no-grupo
            :label="$t(`${P}.PORA_NO_GRUPO`)"
            icon="i-lucide-plus"
            link
            slate
            class="min-h-11"
            @click="emit('alterar', `condicao@${indice}.novo`)"
          />
          <Button
            v-if="confirmando !== indice"
            data-tirar-grupo
            :label="$t(`${P}.TIRAR_GRUPO`)"
            icon="i-lucide-trash-2"
            link
            ruby
            class="min-h-11"
            @click="confirmando = indice"
          />
        </div>
        <div
          v-if="podeMudar && confirmando === indice"
          data-confirmar-tirar-grupo
          role="alert"
          class="flex flex-col gap-2 px-4 py-3 rounded-xl bg-n-ruby-3"
        >
          <p class="mb-0 text-sm text-n-ruby-12">
            {{ $t(`${P}.TIRAR_GRUPO_PERGUNTA`, { n: filhasDe(item).length }) }}
          </p>
          <div class="flex flex-wrap gap-x-5">
            <Button
              data-tirar-grupo-sim
              :label="$t(`${P}.TIRAR_GRUPO_SIM`)"
              link
              ruby
              class="min-h-11"
              @click="tirar(indice)"
            />
            <Button
              data-tirar-grupo-nao
              :label="$t(`${P}.TIRAR_GRUPO_NAO`)"
              link
              slate
              class="min-h-11"
              @click="confirmando = null"
            />
          </div>
        </div>
        <span class="sr-only">{{ $t(`${P}.GRUPO_FECHA`) }}</span>
      </div>
      <div
        v-else
        data-filtro
        class="flex items-center gap-3 p-3 border md:p-4 rounded-2xl border-n-weak bg-n-solid-1"
      >
        <p class="flex-1 mb-0 text-base text-n-slate-12">
          {{ frase(item) }}
        </p>
        <Button
          v-if="podeMudar"
          :label="$t('AUTOMACAO_LIVRE.ALTERAR')"
          slate
          faded
          size="sm"
          class="min-h-11 shrink-0"
          @click="emit('alterar', `condicao@${indice}`)"
        />
      </div>
    </template>

    <p
      v-if="podeMudar && total && !grupos"
      data-dica-do-grupo
      class="mb-0 text-sm text-n-slate-11"
    >
      {{ $t(`${P}.GRUPO_DICA_${topo.modo === 'alguma' ? 'OU' : 'E'}`) }}
    </p>
    <div v-if="podeMudar" class="flex flex-wrap items-center gap-x-5">
      <Button
        data-adicionar-condicao
        :label="$t('AUTOMACAO_LIVRE.CONFIRA.ADICIONAR_CONDICAO')"
        icon="i-lucide-plus"
        link
        slate
        class="min-h-11"
        @click="emit('alterar', 'condicao@novo')"
      />
      <Button
        v-if="total"
        data-por-grupo
        :label="$t(`${P}.POR_GRUPO`)"
        icon="i-lucide-group"
        link
        slate
        class="min-h-11"
        @click="emit('alterar', 'condicao@grupo')"
      />
    </div>
  </div>
</template>
