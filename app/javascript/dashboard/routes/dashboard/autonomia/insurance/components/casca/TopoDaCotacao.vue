<script setup>
import { computed } from 'vue';
import CanaisHeroi from 'dashboard/routes/dashboard/settings/inbox/canais/CanaisHeroi.vue';

// #3704 — o topo único da página Cotação no desenho novo (o topo escuro da casa, o mesmo de Canais). Cada aba monta o
// seu (TopoDoAgente; a Conexão, na #3703) passando o estado numa frase, o selo e a linha de apoio.
// - `destaque`: o problema com o passo que resolve.
// - `plano`: quando o agente está pausado pelo plano, o aviso do plano (sessão "Cotação: oferta") fica no lugar do
//   destaque. Com o `plano` preenchido, o `destaque` não aparece.
// A logo do Aggilizador fica sempre: ela identifica a integração. `alt=""` porque o contexto ao lado já diz o nome.
const props = defineProps({
  // O nome pequeno em cima da frase ("Cotação · Aggilizador").
  contexto: { type: String, required: true },
  frase: { type: String, required: true },
  // { texto, tom }, com tom ok | esp | mal | neutro; null sem selo.
  selo: { type: Object, default: null },
  // A linha de apoio, em pedaços que a tela separa com um ponto: [corretora, usuário mascarado]; [corretora, onde atende].
  linha: { type: Array, default: () => [] },
  // Enquanto lê: a linha de apoio vira um esqueleto, e quem usa leitor de tela ouve `carregando`.
  carregando: { type: String, default: '' },
});

const TOM = {
  ok: 'text-n-teal-11',
  esp: 'text-n-amber-11',
  mal: 'text-n-ruby-11',
  neutro: 'text-n-slate-11',
};
const PONTO = {
  ok: 'bg-n-teal-9',
  esp: 'bg-n-amber-9',
  mal: 'bg-n-ruby-9',
  neutro: 'bg-n-slate-9',
};
const pedacos = computed(() => props.linha.filter(Boolean));
const tom = () => (TOM[props.selo?.tom] ? props.selo.tom : 'neutro');
</script>

<template>
  <CanaisHeroi data-topo-da-cotacao compacto :rotulo="contexto" :frase="frase">
    <template #logo>
      <img
        data-logo-aggilizador
        src="~dashboard/assets/images/cotacao/aggilizador-simbolo.png"
        alt=""
        class="object-contain p-0.5 bg-white rounded-lg size-7"
      />
    </template>
    <template v-if="carregando" #apoio>
      <p data-topo-carregando role="status" class="flex flex-col gap-2">
        <span class="sr-only">{{ carregando }}</span>
        <span
          aria-hidden="true"
          class="block h-4 max-w-full rounded-full w-72 bg-white/15 animate-pulse"
        />
      </p>
    </template>
    <template v-else-if="pedacos.length || selo" #apoio>
      <p
        data-topo-apoio
        class="flex flex-wrap items-center gap-x-3 gap-y-2 !text-base"
      >
        <template v-for="(pedaco, i) in pedacos" :key="i">
          <span
            v-if="i > 0"
            aria-hidden="true"
            class="rounded-full size-1 bg-white/50"
          />
          <span data-topo-linha>{{ pedaco }}</span>
        </template>
        <span
          v-if="selo"
          data-topo-selo
          :data-tom="tom()"
          class="inline-flex items-center gap-1.5 px-2.5 py-0.5 text-sm font-semibold bg-white rounded-full"
          :class="TOM[tom()]"
        >
          <span
            class="rounded-full size-2"
            :class="PONTO[tom()]"
            aria-hidden="true"
          />
          {{ selo.texto }}
        </span>
      </p>
    </template>
    <template v-if="$slots.plano" #destaque>
      <slot name="plano" />
    </template>
    <template v-else-if="$slots.destaque" #destaque>
      <slot name="destaque" />
    </template>
  </CanaisHeroi>
</template>
