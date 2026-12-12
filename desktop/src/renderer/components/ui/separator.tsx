import type * as React from 'react'
import { Separator as SeparatorPrimitive } from 'react-aria-components'

import { cn } from '../../lib/utils'

export function Separator({
  className,
  orientation = 'horizontal',
  ...props
}: Omit<React.ComponentProps<typeof SeparatorPrimitive>, 'className'> & {
  className?: string
}) {
  return (
    <SeparatorPrimitive
      data-slot="separator"
      orientation={orientation}
      className={cn(
        'block shrink-0 border-0 bg-border/60 aria-[orientation=horizontal]:h-px aria-[orientation=horizontal]:w-full aria-[orientation=vertical]:w-px aria-[orientation=vertical]:self-stretch',
        className,
      )}
      {...props}
    />
  )
}
