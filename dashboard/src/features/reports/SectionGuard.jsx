import { Component } from 'react'

// Keeps a failure in one part of the report panel from blanking the whole page.
export default class SectionGuard extends Component {
  constructor(props) {
    super(props)
    this.state = { failed: false }
  }

  static getDerivedStateFromError() {
    return { failed: true }
  }

  componentDidCatch(error) {
    console.error(`${this.props.name} failed:`, error)
  }

  render() {
    if (!this.state.failed) return this.props.children
    return (
      <div className="vendor-notice report-guard" role="alert">
        <p>Couldn&apos;t show the {this.props.name}.</p>
        <button type="button" className="btn btn-outline btn-small" onClick={() => this.setState({ failed: false })}>Try Again</button>
      </div>
    )
  }
}
